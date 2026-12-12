# 🖱️ openlogi-flow

![openlogi-flow architecture: one mouse and keyboard, switched between Linux and Windows and (not yet) macOS over Logitech Easy-Switch](res/architecture-diagram.svg)

A system tray icon (Linux and Windows, with an untested macOS port) that moves a Logitech
Easy-Switch mouse and keyboard
(MX Master 4, MX Keys S, or similar) between computers with one click — and automatically to
a home computer when the screen locks.

---

<a name="table-of-contents"></a>
## 📋 Table of Contents

- [Why this exists](#why-this-exists)
- [Features](#features)
- [How it works](#how-it-works)
- [Host numbers](#host-numbers)
- [Requirements](#requirements)
- [Configuration](#configuration)
- [Installation](#installation)
  - [Linux](#installation-on-linux)
  - [Windows](#installation-on-windows)
  - [macOS (untested)](#installation-on-macos)
- [Known limitations](#known-limitations)
- [License](#license)

---

<a name="why-this-exists"></a>
## 🤔 Why this exists

[OpenLogi](https://github.com/AprilNEA/OpenLogi) has a feature called Flow that's supposed to
switch devices automatically when the mouse crosses a screen edge. In practice, on a setup
with one Linux box on Wayland and one Windows box on Bluetooth, it has two problems:

1. ⚠️ **Edge detection doesn't work on Ubuntu under Wayland.** Wayland doesn't expose what Flow
   needs to detect the screen edge, so Flow silently does nothing in a Wayland session.
2. ⚠️ **Edge detection is unreliable over Bluetooth.** On a Bluetooth-connected computer, the
   keyboard often doesn't follow the mouse across — only the mouse switches. In Ctrl-switch
   mode, Ctrl can also get stuck held down on the machine you're leaving.

Flow does work well over a Bolt receiver on a non-Wayland session. But with one machine on
Bluetooth and another on Wayland, it isn't reliable enough to depend on.

**openlogi-flow is an attempt to work around both problems**, using OpenLogi's lower-level
`diag host-switch` command — which does work reliably everywhere — behind a system tray icon
and a lock-screen hook, instead of relying on Flow's edge detection.

---

<a name="features"></a>
## ✨ Features

- 🖱️ **Tray icon** with a menu built dynamically from your mouse's paired Easy-Switch
  channels: pick a computer, and both mouse and keyboard switch to it. The channel you're
  currently on doesn't get a "switch to" entry (switching to yourself is pointless).
- ✏️ **Rename a channel** right from the tray menu — including the one you're currently on.
  OpenLogi's own GUI doesn't offer this; the icon calls `openlogi api easy-switch` directly,
  which writes the new name straight onto the physical device. It persists across restarts
  and is visible from every computer that sees the same device.
- 🔒 **Lock screen → switch to home.** When you lock your screen, mouse and keyboard
  automatically switch to a configured "home" channel — by default the first channel (host 0).

---

<a name="how-it-works"></a>
## ⚙️ How it works

- ✅ **Devices** are found dynamically: every device that is online and supports Easy-Switch
  (`openlogi api devices`). Nothing is hardcoded.
- ✅ **Destinations** come from the Easy-Switch channels of the device itself
  (`openlogi api easy-switch`). The name is whatever that device has stored for that channel.
  The channel you're currently on doesn't get a "switch to" entry, but does get a rename entry.
- Want a different name (e.g. a Bolt channel that's just called "Logitech Bolt receiver")?
  Click the pencil item next to it in the tray menu, type the new name, press Enter. This
  writes the name onto the device itself (`openlogi api easy-switch --channel --name`,
  deliberately without `--save` — the device keeps Easy-Switch names itself), so it's visible
  from every computer that sees the same device, not just this one.
- A partial switch (mouse moves, keyboard doesn't) is fixed with the Easy-Switch button on the
  device itself. The menu reads channels from one source device, the mouse first.

---

<a name="host-numbers"></a>
## 🔢 Host numbers

`--host` is **zero-based**: host 0 is Easy-Switch channel 1, host 1 is channel 2, host 2 is
channel 3. The menu does this conversion for you.

---

<a name="requirements"></a>
## 📦 Requirements

- [OpenLogi](https://github.com/AprilNEA/OpenLogi) on every computer, with its agent running.
  On Windows, OpenLogi must start automatically at login, or the icon won't work.
- Devices paired to an Easy-Switch channel on every computer.
- `git`, to clone this repo (not a default Windows component — on a fresh machine, install it
  first with `winget install --id Git.Git -e --source winget`, then open a new terminal so
  `PATH` picks it up).
- **Linux:** `jq`, `gdbus` (ships with GNOME), the GTK/AppIndicator Python bindings
  (`python3-gi`, `gir1.2-gtk-3.0`, `gir1.2-ayatanaappindicator3-0.1`), and a GNOME Shell
  extension that supports AppIndicators (e.g. `ubuntu-appindicators` on Ubuntu) — without it,
  GNOME Shell won't show the icon at all. `install.sh` checks all of this and offers to
  install what's missing.
- **Windows:** PowerShell (included). On a fresh machine the default execution policy blocks
  running *any* script, including `install.ps1` itself — that's why the install command below
  starts with `-ExecutionPolicy Bypass`. `install.ps1` then relaxes the policy for your user
  account so future runs (and the scheduled task) don't need that flag.
- **macOS (untested, see below):** Homebrew, `jq` (`brew install jq`), Python 3, and the
  `rumps` and `pyobjc-framework-Cocoa` pip packages (`install-macos.sh` installs these two
  for you with `pip3 install --user` if they're missing).

---

<a name="configuration"></a>
## 🛠️ Configuration (optional)

Without a config file, everything works; the home machine is then channel 1 (host 0). For a
different home machine, copy `config.example.json` to:

- Linux: `~/.config/logi-switch/config.json`
- Windows: `%APPDATA%\logi-switch\config.json`
- macOS: `~/Library/Application Support/logi-switch/config.json`

and set `home` to the zero-based host number of the machine everything should go to when the
screen locks.

---

<a name="installation"></a>
## 🔧 Installation

On each OS the installation starts with the following 2 commands.

```bash
git clone https://github.com/johantre/openlogi-flow.git
cd openlogi-flow
```

Then pick your OS below.

<a name="installation-on-linux"></a>
### <img src="res/os-linux-icon.svg" width="20" height="20" valign="middle" alt=""> Linux

```bash
./install.sh
```

- checks dependencies (`jq`, `gdbus`, the GTK/AppIndicator Python bindings, and the GNOME
  AppIndicator extension) and offers to install missing `apt` packages;
- copies the scripts to `~/.local/share/openlogi-flow`;
- disables any older autostart entry that doesn't point there, and stops processes still
  running from it;
- sets up two **systemd user services** (`openlogi-flow-tray`, `openlogi-flow-lock-watch`)
  that start at login and restart themselves on failure — more robust than a plain
  `~/.config/autostart` entry.

Useful commands afterwards:

```bash
systemctl --user status openlogi-flow-tray openlogi-flow-lock-watch      # status
journalctl --user -u openlogi-flow-tray -u openlogi-flow-lock-watch -f   # logs
./install.sh --uninstall                                                 # remove
```

`logi-lock-watch.sh` listens for GNOME's lock signal and sends the devices to the home
machine. Note: it also triggers on automatic locking after inactivity.

---

<a name="installation-on-windows"></a>
### <img src="res/os-windows-icon.svg" width="20" height="20" valign="middle" alt=""> Windows

```powershell
powershell -ExecutionPolicy Bypass -File install.ps1
```

- checks that `openlogi` is on the `PATH` and relaxes the execution policy for the current
  user if needed;
- copies the scripts to `%LOCALAPPDATA%\openlogi-flow`;
- disables any older Startup shortcut / running tray process that doesn't point there yet
  (moved out of the Startup folder entirely, not just renamed there — a leftover file with an
  unrecognized extension sitting in Startup makes Windows pop an "Select an app to open this
  file" dialog at login);
- creates a Startup shortcut so the tray icon starts at login, and **starts it right away**
  (no need to log off/on first). The shortcut runs the tray through a small generated
  `run-tray-hidden.vbs` (`wscript.exe` + `WScript.Shell.Run(..., 0, False)`) instead of calling
  `powershell.exe -WindowStyle Hidden` directly — with Windows Terminal set as the default
  terminal app (Windows 11's default), that flag is ignored and an empty terminal window shows
  up anyway;
- creates a Task Scheduler task, triggered "on workstation lock", that switches the devices
  to the home machine. This step needs elevation (confirmed on a real machine: it fails with
  "Access is denied" otherwise); `install.ps1` itself keeps running as your normal user, and
  only pops a single UAC prompt for this one step, in a short separate elevated process.

Useful commands afterwards:

```powershell
Get-CimInstance Win32_Process | Where-Object CommandLine -match "logi-tray\.ps1"   # tray status
Get-ScheduledTask -TaskName "openlogi-flow-lock-watch" | Select-Object State       # lock-watch status
Get-Content "$env:USERPROFILE\logi-switch.log" -Tail 20                           # logs
powershell -ExecutionPolicy Bypass -File install.ps1 -Uninstall                    # remove
```

Left-click or right-click the icon to open the menu.
New tray icons often land in the hidden-icons overflow (the little arrow next to the clock).

> ⚠️ If you click "No" on the UAC prompt (or it fails for another reason), `install.ps1`
> prints the manual steps instead of failing: create a Task Scheduler task yourself with
> trigger "On workstation lock" and action
> `wscript.exe "%LOCALAPPDATA%\openlogi-flow\run-switch-hidden.vbs"`.
> The tray icon itself is unaffected either way — you just won't switch automatically on lock.

---

<a name="installation-on-macos"></a>
### <img src="res/os-apple-icon.svg" width="20" height="20" valign="middle" alt=""> macOS (untested)

> ⚠️ **This port has been written but not yet tested on a real Mac.** OpenLogi itself is
> officially supported on macOS (`brew install --cask openlogi`); what's untested here is
> *openlogi-flow's own* port — the lock-detection mechanism and the tray icon are built on
> macOS APIs that this project has not yet exercised against real hardware or a real screen
> lock. A [GitHub Actions workflow](.github/workflows/macos-ci.yml) checks everything that
> *can* be checked without a Mac and real Logitech hardware (syntax, launchd plist validity,
> the tray process starting without crashing, lock-watch reacting to a synthetically-posted
> lock notification) — but not an actual Easy-Switch channel switch. If you have a Mac and
> some time to spare, testing this and reporting back (or opening a PR with fixes) would be
> very welcome.

```bash
./install-macos.sh
```

- checks `openlogi` and `jq` are on the `PATH` (offers to install `jq` via `brew` if missing);
- installs the `rumps` (tray) and `pyobjc-framework-Cocoa` (lock detection) pip packages for
  the current user if they're missing — if either still can't be imported afterwards, only
  the other component is installed, same "no silent partial install" rule as on Linux/Windows;
- copies the scripts to `~/Library/Application Support/openlogi-flow`;
- creates two **launchd user agents** (`com.openlogi-flow.tray`,
  `com.openlogi-flow.lock-watch`) that start at login and restart on a crash
  (`KeepAlive` / `SuccessfulExit: false`), the launchd equivalent of Linux's systemd
  `Restart=on-failure`.

Useful commands afterwards:

```bash
launchctl print gui/$(id -u)/com.openlogi-flow.tray          # tray status
launchctl print gui/$(id -u)/com.openlogi-flow.lock-watch    # lock-watch status
tail -f ~/Library/Logs/openlogi-flow/tray.log                 # tray log
tail -f ~/Library/Logs/openlogi-flow/lock-watch.log           # lock-watch log
./install-macos.sh --uninstall                                 # remove
```

`macos/logi-lock-watch.py` listens for the `com.apple.screenIsLocked` distributed
notification (macOS has no equivalent of the GNOME D-Bus signal Linux uses) and sends the
devices to the home machine, same as on Linux/Windows.

---

<a name="known-limitations"></a>
## ⚠️ Known limitations

- `host-switch` is "fire-and-forget": it doesn't confirm the device actually arrived.
- Over Bluetooth, a device can take a few seconds to reconnect after switching. A Bolt
  receiver is noticeably faster.
- If the devices are on another computer, they aren't connected here, and the menu shows "No
  connected devices found". You can only switch them from the machine they're currently on, or
  with the Easy-Switch button.
- Automatic switching on shutdown is not implemented.
- macOS support is **untested on real hardware** (see
  [Installation on macOS](#installation-on-macos)): the code is written and CI-checked, but
  nobody has yet confirmed it against an actual screen lock or an actual Easy-Switch channel
  switch on a Mac.

---

<a name="license"></a>
## 📜 License

This project is licensed under the Creative Commons Attribution-NonCommercial 4.0
International License (CC BY-NC 4.0). This means you can:

- Share — copy and redistribute the material in any medium or format
- Adapt — remix, transform, and build upon the material

Under the following terms:

- Attribution — you must give appropriate credit, provide a link to the license, and indicate
  if changes were made.
- NonCommercial — you may not use the material for commercial purposes.
- No additional restrictions — you may not apply legal terms or technological measures that
  legally restrict others from doing anything the license permits.

See the [LICENSE](LICENSE) file for details.

---

**Made with ❤️ for a mouse and keyboard that actually follow you**
