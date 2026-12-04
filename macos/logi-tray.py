#!/usr/bin/env python3
"""Menu bar icon (macOS) to move the mouse and keyboard to another computer.

Same menu-building logic as linux/logi-tray.py (see that file's docstring for the full
rationale behind the rename feature), ported from GTK/AppIndicator to rumps, since macOS
needs its own menu bar framework -- there is no GTK/AppIndicator equivalent there.

Requires: rumps, and logi-switch.sh (next to this script).

NOT YET TESTED ON REAL HARDWARE -- see the repo README for status.
"""
import json
import os
import subprocess

import rumps

HERE = os.path.dirname(os.path.abspath(__file__))
SWITCH = os.path.join(HERE, "logi-switch.sh")
REFRESH_SECONDS = 10


def run_json(*args):
    """Run `openlogi <args>` and return the JSON, or None on failure."""
    try:
        result = subprocess.run(
            ["openlogi", *args], capture_output=True, text=True, timeout=5
        )
        data = json.loads(result.stdout)
    except (OSError, subprocess.TimeoutExpired, json.JSONDecodeError):
        return None
    return data if data.get("ok") else None


def source_device():
    """One active Easy-Switch device to use as the source of channel info (mouse first)."""
    data = run_json("api", "devices")
    if not data:
        return None
    devices = [
        d
        for d in data["data"]["devices"]
        if d.get("online") and d.get("capabilities", {}).get("easy_switch")
    ]
    devices.sort(key=lambda d: d.get("kind") != "mouse")
    return devices[0] if devices else None


def targets():
    """List of channel-info dicts for every paired channel, including the current one
    (flagged with is_current, so rebuild_menu only shows a rename option for it)."""
    device = source_device()
    if device is None:
        return []
    data = run_json("api", "easy-switch", "--device", device["id"])
    if not data:
        return []
    info = data["data"]
    result = []
    for channel in info["channels"]:
        if not channel.get("paired"):
            continue
        name = channel.get("name") or f"Channel {channel['channel']}"
        result.append(
            {
                "host": channel["channel"] - 1,  # host is zero-based
                "name": name,
                "channel": channel["channel"],  # channel is ONE-based (as on the device itself)
                "device_id": device["id"],
                "is_current": channel["channel"] == info["current_channel"],
            }
        )
    return result


def switch(host):
    subprocess.run([SWITCH, str(host)])


def rename(device_id, channel, current_name):
    """Show the rename dialog and apply the new name. Returns True if it changed."""
    response = rumps.Window(
        message="New name (max 24 characters):",
        title="Rename channel",
        default_text=current_name,
        ok="OK",
        cancel="Cancel",
        dimensions=(260, 22),
    ).run()
    if response.clicked != 1:
        return False
    new_name = response.text.strip()[:24]
    if not new_name or new_name == current_name:
        return False
    # Deliberately NO --save: the device keeps Easy-Switch names itself (OpenLogi's own
    # error message if you do pass --save: "the device keeps Easy-Switch names itself").
    subprocess.run(
        [
            "openlogi", "api", "easy-switch",
            "--device", device_id,
            "--channel", str(channel),
            "--name", new_name,
        ]
    )
    return True


class LogiTrayApp(rumps.App):
    def __init__(self):
        super().__init__("logi-switch", title="⌨", quit_button="Quit")
        self.items = None
        self.refresh(force=True)
        rumps.Timer(self.tick, REFRESH_SECONDS).start()

    def tick(self, _timer):
        self.refresh()

    def refresh(self, force=False):
        items = targets()
        if force or items != self.items:  # only rebuild on a change
            self.items = items
            self.rebuild_menu(items)

    def rebuild_menu(self, items):
        self.menu.clear()
        if not items:
            empty = rumps.MenuItem("No connected devices found")
            empty.set_callback(None)
            self.menu.add(empty)
            return

        others = [item for item in items if not item["is_current"]]
        current = next((item for item in items if item["is_current"]), None)

        for item in others:
            host, name = item["host"], item["name"]
            channel, device_id = item["channel"], item["device_id"]

            self.menu.add(
                rumps.MenuItem(f"Switch to {name}", callback=lambda _s, h=host: switch(h))
            )
            self.menu.add(
                rumps.MenuItem(
                    f"✏ Rename {name}...",
                    callback=lambda _s, d=device_id, c=channel, n=name: (
                        self.refresh(force=True) if rename(d, c, n) else None
                    ),
                )
            )

        if current is not None:
            name = current["name"]
            channel, device_id = current["channel"], current["device_id"]
            self.menu.add(
                rumps.MenuItem(
                    f"✏ Rename {name}... (this device)",
                    callback=lambda _s, d=device_id, c=channel, n=name: (
                        self.refresh(force=True) if rename(d, c, n) else None
                    ),
                )
            )


if __name__ == "__main__":
    LogiTrayApp().run()
