#!/usr/bin/env python3
"""Install or remove the QGC mods for the current user. Needs only Python 3.

    python3 scripts/install.py                 install the flight display and the map scaling fix
    python3 scripts/install.py --no-map-fix    install the flight display only
    python3 scripts/install.py --undo          put both settings back as they were

Close QGroundControl first: it rewrites its settings file while it runs.
"""
import argparse
import hashlib
import json
import re
import shutil
import subprocess
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
HOME = Path.home()
SOURCE = REPO / "panels" / "flight-display"
DATA = HOME / ".local/share/qgc-mods"
PANEL = DATA / "FlightDisplay.qml"
FONTS = DATA / "fonts"
STATE = DATA / "state.json"
SETTINGS = HOME / ".config/QGroundControl/QGroundControl.ini"
LAUNCHER = HOME / ".local/share/applications/qgroundcontrol.desktop"

GROUP, KEY = "FlyView", "instrumentQmlFile2"
MAP_FIX = "QT_ENABLE_HIGHDPI_SCALING=0"
TESTED = {"9a47e4cf269d9e4f897f582f6b19aa7ebf1e9e67c9d68a532a45b541354bc344": "5.1.5 (x86_64)"}


def get_setting(text):
    """Value of KEY in [GROUP], or None."""
    group = None
    for line in text.splitlines():
        if line.startswith("["):
            group = line.strip()[1:-1]
        elif group == GROUP and line.startswith(KEY + "="):
            return line.split("=", 1)[1]
    return None


def set_setting(text, value):
    """Return text with KEY set in [GROUP], or removed when value is None. Nothing else changes."""
    lines = text.splitlines()
    start = next((i for i, line in enumerate(lines) if line.strip() == f"[{GROUP}]"), None)
    if start is None:
        if value is not None:
            lines += ["", f"[{GROUP}]", f"{KEY}={value}"]
        return "\n".join(lines) + "\n"
    end = next((i for i in range(start + 1, len(lines)) if lines[i].startswith("[")), len(lines))
    at = next((i for i in range(start + 1, end) if lines[i].startswith(KEY + "=")), None)
    if value is None:
        if at is not None:
            del lines[at]
    elif at is not None:
        lines[at] = f"{KEY}={value}"
    else:
        lines.insert(start + 1, f"{KEY}={value}")
    return "\n".join(lines) + "\n"


def add_map_fix(text):
    return re.sub(r"^Exec=(?!env )(.*)$", rf"Exec=env {MAP_FIX} \1", text, count=1, flags=re.M)


def remove_map_fix(text):
    return text.replace(f"Exec=env {MAP_FIX} ", "Exec=", 1)


def write(path, text):
    """Replace a file in one step, so an interruption cannot leave half a settings file."""
    tmp = path.with_name(path.name + ".qgc-mods-tmp")
    tmp.write_text(text, encoding="utf-8")
    shutil.copymode(path, tmp)
    tmp.replace(path)


def check_version():
    match = re.search(r"(/\S+\.AppImage)", LAUNCHER.read_text(encoding="utf-8")) if LAUNCHER.exists() else None
    app = Path(match.group(1)) if match else HOME / "Applications/QGroundControl-x86_64.AppImage"
    if not app.exists():
        print("Note: could not find the QGroundControl AppImage, so its version was not checked.")
        return
    digest = hashlib.sha256()
    with app.open("rb") as f:
        while chunk := f.read(1 << 20):
            digest.update(chunk)
    version = TESTED.get(digest.hexdigest())
    if version:
        print(f"QGroundControl {version}: tested with this panel.")
    else:
        print("WARNING: this is not the QGroundControl build the panel was tested with (5.1.5, x86_64).\n"
              "         Check the panel in SITL before you fly with it.")


def install(map_fix):
    if not SETTINGS.exists():
        sys.exit("No QGroundControl settings found. Start QGroundControl once, close it, then run this again.")
    check_version()
    state = json.loads(STATE.read_text()) if STATE.exists() else {}
    text = SETTINGS.read_text(encoding="utf-8")

    DATA.mkdir(parents=True, exist_ok=True)
    backup = SETTINGS.with_name(SETTINGS.name + ".before-qgc-mods")
    if not backup.exists():
        shutil.copy2(SETTINGS, backup)
    shutil.copyfile(SOURCE / PANEL.name, PANEL)
    shutil.copytree(SOURCE / "fonts", FONTS, dirs_exist_ok=True)
    current = get_setting(text)
    if current != PANEL.as_uri():
        state["previous_panel"] = current

    if map_fix and LAUNCHER.exists():
        launcher = LAUNCHER.read_text(encoding="utf-8")
        fixed = add_map_fix(launcher)
        if fixed != launcher:
            write(LAUNCHER, fixed)
            state["map_fix"] = True
            print("Map scaling fix added to the QGroundControl menu entry.")
        elif MAP_FIX in launcher:
            print("Map scaling fix is already in the menu entry.")
        else:
            print(f"Menu entry already uses 'env', so it was left alone. Add {MAP_FIX} to it by hand.")
    elif map_fix:
        print(f"No menu entry at {LAUNCHER}, so the map scaling fix was skipped.")

    STATE.write_text(json.dumps(state, indent=2))
    write(SETTINGS, set_setting(text, PANEL.as_uri()))
    print("Flight display installed. Start QGroundControl to see it.")


def undo():
    state = json.loads(STATE.read_text()) if STATE.exists() else {}
    if SETTINGS.exists():
        text = SETTINGS.read_text(encoding="utf-8")
        if get_setting(text) == PANEL.as_uri():     # leave it alone if another panel was chosen since
            write(SETTINGS, set_setting(text, state.get("previous_panel")))
    if state.get("map_fix") and LAUNCHER.exists():
        write(LAUNCHER, remove_map_fix(LAUNCHER.read_text(encoding="utf-8")))
    for path in (PANEL, STATE):
        path.unlink(missing_ok=True)
    shutil.rmtree(FONTS, ignore_errors=True)
    print("QGC mods removed.")


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--no-map-fix", action="store_true")
    ap.add_argument("--undo", action="store_true")
    args = ap.parse_args()
    if subprocess.run(["pgrep", "-x", "QGroundControl"], stdout=subprocess.DEVNULL).returncode == 0:
        sys.exit("QGroundControl is running. Close it, then run this again.")
    undo() if args.undo else install(not args.no_map_fix)


if __name__ == "__main__":
    main()
