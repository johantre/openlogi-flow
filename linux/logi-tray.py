#!/usr/bin/env python3
"""Tray-icoon in de GNOME-bovenbalk om muis en toetsenbord naar een andere computer te zetten.

Het menu wordt opgebouwd uit de Easy-Switch-kanalen van het apparaat zelf
(`openlogi api easy-switch`): de namen komen uit het apparaat, het kanaal waarop je nu zit
wordt weggelaten. Wil je een andere naam, hernoem het kanaal dan in OpenLogi.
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
    """Voer `openlogi <args>` uit en geef de JSON terug, of None bij een fout."""
    try:
        result = subprocess.run(
            ["openlogi", *args], capture_output=True, text=True, timeout=5
        )
        data = json.loads(result.stdout)
    except (OSError, subprocess.TimeoutExpired, json.JSONDecodeError):
        return None
    return data if data.get("ok") else None


def source_device():
    """Eén actief Easy-Switch-apparaat als bron voor de kanaalinformatie (muis eerst)."""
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
    """Lijst van (hostnummer, naam) voor alle gekoppelde kanalen behalve het huidige."""
    device = source_device()
    if device is None:
        return []
    data = run_json("api", "easy-switch", "--device", device["id"])
    if not data:
        return []
    info = data["data"]
    result = []
    for channel in info["channels"]:
        if not channel.get("paired") or channel["channel"] == info["current_channel"]:
            continue
        name = channel.get("name") or f"Kanaal {channel['channel']}"
        result.append((channel["channel"] - 1, name))  # host is nul-gebaseerd
    return result


def switch(host):
    subprocess.run([SWITCH, str(host)])


def build_menu(items):
    menu = Gtk.Menu()
    if not items:
        empty = Gtk.MenuItem(label="Geen verbonden apparaten gevonden")
        empty.set_sensitive(False)
        menu.append(empty)
    for host, name in items:
        entry = Gtk.MenuItem(label=f"Naar {name}")
        entry.connect("activate", lambda _w, h=host: switch(h))
        menu.append(entry)
    quit_item = Gtk.MenuItem(label="Afsluiten")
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

    def refresh():
        items = targets()
        if items != state["items"]:  # alleen herbouwen bij een wijziging
            state["items"] = items
            indicator.set_menu(build_menu(items))
        return True  # timer blijft lopen

    refresh()
    GLib.timeout_add_seconds(REFRESH_SECONDS, refresh)
    Gtk.main()


if __name__ == "__main__":
    main()
