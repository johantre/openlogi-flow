#!/usr/bin/env python3
"""Waits for the screen to lock (macOS) and then switches the mouse and keyboard
to the "home machine".

Home machine: key "home" in the config file (optional), otherwise host 0
(Easy-Switch channel 1).

macOS has no equivalent of GNOME's `org.gnome.ScreenSaver` D-Bus signal
(linux/logi-lock-watch.sh), so this listens instead for the "com.apple.screenIsLocked"
distributed notification, which macOS posts system-wide on lock -- the standard,
documented way other macOS automation tools (not just this one) detect a screen lock
without polling.

Requires: pyobjc-framework-Cocoa, and logi-switch.sh (next to this script).

NOT YET TESTED ON REAL HARDWARE -- see the repo README for status. The distributed
notification's existence and name are well documented, but this project has not yet
confirmed on a real Mac that locking the screen actually fires it and that this script
reacts correctly; only the logic (does it call logi-switch.sh with the right host when
the notification arrives) has been exercised with a synthetically posted notification,
in CI (see .github/workflows/macos-ci.yml).
"""
import json
import os
import subprocess

from Foundation import NSDistributedNotificationCenter, NSObject
from PyObjCTools import AppHelper

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
SWITCH_SCRIPT = os.path.join(SCRIPT_DIR, "logi-switch.sh")
CONFIG_PATH = os.environ.get(
    "LOGI_SWITCH_CONFIG",
    os.path.expanduser("~/Library/Application Support/logi-switch/config.json"),
)


def home_host():
    try:
        with open(CONFIG_PATH) as f:
            return int(json.load(f).get("home", 0))
    except (OSError, ValueError, TypeError, json.JSONDecodeError):
        return 0


class LockObserver(NSObject):
    def screenLocked_(self, notification):
        subprocess.Popen([SWITCH_SCRIPT, str(home_host())])


def main():
    # Kept alive for the life of the process by being assigned to a module-level name --
    # NSDistributedNotificationCenter does not retain its observer.
    global _observer
    _observer = LockObserver.alloc().init()
    center = NSDistributedNotificationCenter.defaultCenter()
    center.addObserver_selector_name_object_(
        _observer, "screenLocked:", "com.apple.screenIsLocked", None
    )
    AppHelper.runConsoleEventLoop()


if __name__ == "__main__":
    main()
