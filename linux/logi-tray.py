#!/usr/bin/env python3
"""Tray icon in the GNOME top bar to move the mouse and keyboard to another computer.

The menu is built from the device's own Easy-Switch channels
(`openlogi api easy-switch`): the names come straight from the device. The channel you're
currently on doesn't get a "Switch to X" entry (switching to yourself is pointless), but it
does get a rename entry, at the bottom of the menu. You can rename a channel right from this
menu (the pencil item next to each host): it writes the name straight onto the device itself
via `openlogi api easy-switch --channel --name` (confirmed on a real machine that this is
permanent, and visible from every computer that sees the same device -- the name lives on the
device, not in OpenLogi's own configuration, and OpenLogi's own GUI doesn't offer this at all).
"""
import json
import os
import subprocess

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("AyatanaAppIndicator3", "0.1")
from gi.repository import AyatanaAppIndicator3 as AppIndicator  # noqa: E402
from gi.repository import GLib, Gtk  # noqa: E402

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
    (flagged with is_current, so build_menu only shows a rename option for it)."""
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
    dialog = Gtk.Dialog(title="Rename channel", flags=0)
    dialog.add_buttons("Cancel", Gtk.ResponseType.CANCEL, "OK", Gtk.ResponseType.OK)
    dialog.set_default_response(Gtk.ResponseType.OK)

    box = dialog.get_content_area()
    box.set_spacing(6)
    box.set_border_width(10)
    label = Gtk.Label(label="New name (max 24 characters):", xalign=0)
    box.add(label)
    entry = Gtk.Entry()
    entry.set_text(current_name)
    entry.set_max_length(24)
    entry.set_activates_default(True)  # Enter in the field = OK, not a switch
    box.add(entry)
    dialog.show_all()

    response = dialog.run()
    new_name = entry.get_text().strip() if response == Gtk.ResponseType.OK else None
    dialog.destroy()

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


def build_menu(items, on_renamed):
    menu = Gtk.Menu()
    if not items:
        empty = Gtk.MenuItem(label="No connected devices found")
        empty.set_sensitive(False)
        menu.append(empty)
    others = [item for item in items if not item["is_current"]]
    current = next((item for item in items if item["is_current"]), None)

    for item in others:
        host, name = item["host"], item["name"]
        channel, device_id = item["channel"], item["device_id"]

        switch_entry = Gtk.MenuItem(label=f"Switch to {name}")
        switch_entry.connect("activate", lambda _w, h=host: switch(h))
        menu.append(switch_entry)

        rename_entry = Gtk.MenuItem(label=f"✏ Rename {name}...")
        rename_entry.connect(
            "activate",
            lambda _w, d=device_id, c=channel, n=name: on_renamed()
            if rename(d, c, n)
            else None,
        )
        menu.append(rename_entry)

    if current is not None:
        name = current["name"]
        channel, device_id = current["channel"], current["device_id"]
        rename_entry = Gtk.MenuItem(label=f"✏ Rename {name}... (this device)")
        rename_entry.connect(
            "activate",
            lambda _w, d=device_id, c=channel, n=name: on_renamed()
            if rename(d, c, n)
            else None,
        )
        menu.append(rename_entry)

    quit_item = Gtk.MenuItem(label="Quit")
    quit_item.connect("activate", lambda _w: Gtk.main_quit())
    menu.append(quit_item)
    menu.show_all()
    return menu


def main():
    indicator = AppIndicator.Indicator.new(
        "logi-switch", "input-keyboard", AppIndicator.IndicatorCategory.HARDWARE
    )
    indicator.set_status(AppIndicator.IndicatorStatus.ACTIVE)

    state = {"items": None}

    def refresh(force=False):
        items = targets()
        if force or items != state["items"]:  # only rebuild on a change
            state["items"] = items
            indicator.set_menu(build_menu(items, lambda: refresh(force=True)))
        return True  # keep the timer running

    refresh()
    GLib.timeout_add_seconds(REFRESH_SECONDS, refresh)
    Gtk.main()


if __name__ == "__main__":
    main()
