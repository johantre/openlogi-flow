#!/usr/bin/env python3
"""Tray-icoon in de GNOME-bovenbalk om muis en toetsenbord naar een andere computer te zetten.

Het menu wordt opgebouwd uit de Easy-Switch-kanalen van het apparaat zelf
(`openlogi api easy-switch`): de namen komen uit het apparaat. Het kanaal waarop je nu zit
krijgt geen "Naar X" (switchen naar jezelf heeft geen zin), maar wel een hernoem-item,
onderaan het menu. Een kanaal hernoemen kan rechtstreeks via dit menu (het potlood-item
naast elke host): dat schrijft de naam rechtstreeks op het apparaat zelf weg via
`openlogi api easy-switch --channel --name` (bevestigd op een echte machine dat dit blijvend
is, ook zichtbaar vanop andere computers die hetzelfde apparaat zien -- de naam zit op het
apparaat, niet in OpenLogi's eigen configuratie, en OpenLogi's GUI biedt dit zelf niet aan).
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
    """Lijst van kanaalinfo-dicts voor alle gekoppelde kanalen, inclusief het huidige
    (gemarkeerd met is_current, zodat build_menu daar enkel een hernoem-optie voor toont)."""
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
        name = channel.get("name") or f"Kanaal {channel['channel']}"
        result.append(
            {
                "host": channel["channel"] - 1,  # host is nul-gebaseerd
                "name": name,
                "channel": channel["channel"],  # kanaal is EEN-gebaseerd (zoals op het apparaat)
                "device_id": device["id"],
                "is_current": channel["channel"] == info["current_channel"],
            }
        )
    return result


def switch(host):
    subprocess.run([SWITCH, str(host)])


def rename(device_id, channel, current_name):
    """Toon het hernoem-dialoogvenster en pas de naam aan. Geeft True terug bij een wijziging."""
    dialog = Gtk.Dialog(title="Kanaal hernoemen", flags=0)
    dialog.add_buttons("Annuleren", Gtk.ResponseType.CANCEL, "OK", Gtk.ResponseType.OK)
    dialog.set_default_response(Gtk.ResponseType.OK)

    box = dialog.get_content_area()
    box.set_spacing(6)
    box.set_border_width(10)
    label = Gtk.Label(label="Nieuwe naam (max 24 tekens):", xalign=0)
    box.add(label)
    entry = Gtk.Entry()
    entry.set_text(current_name)
    entry.set_max_length(24)
    entry.set_activates_default(True)  # Enter in het veld = OK, geen switch
    box.add(entry)
    dialog.show_all()

    response = dialog.run()
    new_name = entry.get_text().strip() if response == Gtk.ResponseType.OK else None
    dialog.destroy()

    if not new_name or new_name == current_name:
        return False
    # Bewust GEEN --save: het apparaat bewaart Easy-Switch-namen zelf (OpenLogi's eigen
    # foutmelding als je --save wel meegeeft: "the device keeps Easy-Switch names itself").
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
        empty = Gtk.MenuItem(label="Geen verbonden apparaten gevonden")
        empty.set_sensitive(False)
        menu.append(empty)
    others = [item for item in items if not item["is_current"]]
    current = next((item for item in items if item["is_current"]), None)

    for item in others:
        host, name = item["host"], item["name"]
        channel, device_id = item["channel"], item["device_id"]

        switch_entry = Gtk.MenuItem(label=f"Naar {name}")
        switch_entry.connect("activate", lambda _w, h=host: switch(h))
        menu.append(switch_entry)

        rename_entry = Gtk.MenuItem(label=f"✏ {name} hernoemen...")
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
        rename_entry = Gtk.MenuItem(label=f"✏ {name} hernoemen... (dit toestel)")
        rename_entry.connect(
            "activate",
            lambda _w, d=device_id, c=channel, n=name: on_renamed()
            if rename(d, c, n)
            else None,
        )
        menu.append(rename_entry)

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

    def refresh(force=False):
        items = targets()
        if force or items != state["items"]:  # alleen herbouwen bij een wijziging
            state["items"] = items
            indicator.set_menu(build_menu(items, lambda: refresh(force=True)))
        return True  # timer blijft lopen

    refresh()
    GLib.timeout_add_seconds(REFRESH_SECONDS, refresh)
    Gtk.main()


if __name__ == "__main__":
    main()
