"""Publish aggregate progress only. Never read file contents or browser history."""
import json
import os
from pathlib import Path
import subprocess
import time

from gi.repository import Gio, GLib

folder = Path(subprocess.check_output(["xdg-user-dir", "DOWNLOAD"], text=True).strip())
launchers = {}
files = {}
last = None


def publish():
    global last
    now = time.monotonic()
    active = [v for v in launchers.values() if now - v[1] < 120]
    partials = [v for v in files.values() if now - v[1] < 120]
    fractions = [v[0] for v in active if v[0] is not None]
    state = dict(active=bool(active or partials),
                 percent=round(100 * sum(fractions) / len(fractions)) if fractions else -1,
                 size=sum(v[0] for v in partials))
    if state != last:
        print(json.dumps(state), flush=True)
        last = state


def launcher_update(bus, sender, path, interface, signal, params):
    uri, props = params.unpack()
    key = (sender, uri)
    if props.get("progress-visible") is False:
        launchers.pop(key, None)
    elif "progress" in props or props.get("progress-visible"):
        value = props.get("progress", launchers.get(key, (None,))[0])
        launchers[key] = (max(0, min(1, value)) if isinstance(value, (int, float)) else None,
                          time.monotonic())
    else:
        return
    publish()


def sender_gone(bus, sender, path, interface, signal, params):
    name, _, owner = params.unpack()
    if not owner:
        for key in list(launchers):
            if key[0] == name:
                del launchers[key]
                publish()


def partial(path):
    return path and path.endswith((".crdownload", ".part", ".download"))


def sample(path):
    try:
        info = os.stat(path, follow_symlinks=False)
        age = max(0, time.time() - info.st_mtime)
        files[path] = (info.st_size, time.monotonic() - age)
    except OSError:
        files.pop(path, None)


def changed(monitor, file, other, event):
    for entry in (file, other):
        if entry and partial(entry.get_path()):
            sample(entry.get_path())
    publish()


def tick():
    for path in list(files):
        sample(path)
    publish()
    return True


bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
bus.signal_subscribe(None, "com.canonical.Unity.LauncherEntry", "Update", None, None,
                     Gio.DBusSignalFlags.NONE, launcher_update)
bus.signal_subscribe("org.freedesktop.DBus", "org.freedesktop.DBus", "NameOwnerChanged",
                     "/org/freedesktop/DBus", None, Gio.DBusSignalFlags.NONE, sender_gone)
if folder.is_dir():
    monitor = Gio.File.new_for_path(str(folder)).monitor_directory(Gio.FileMonitorFlags.WATCH_MOVES, None)
    monitor.set_rate_limit(250)
    monitor.connect("changed", changed)
    for path in folder.iterdir():
        if partial(str(path)):
            sample(str(path))
tick()
GLib.timeout_add_seconds(1, tick)
GLib.MainLoop().run()
