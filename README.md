# qgc-mods

Changes to QGroundControl that work with the stock AppImage, with no custom build.

| Mod | What it does |
| --- | --- |
| [Flight display](panels/flight-display/) | Fly View instrument panel that is readable in sunlight, with a night mode and a status bar |
| [Wyvern Link temperature](wyvern/) | Optional: video transmitter temperature in the status bar |
| Map scaling fix | Sharp map tiles on high-DPI screens, by starting QGC with `QT_ENABLE_HIGHDPI_SCALING=0` |

Tested with QGroundControl **5.1.5**, Linux x86_64. Another version may break the panel, so repeat the checks below after any QGC update.

## Install

Start QGroundControl at least once, then close it.

```bash
git clone https://github.com/osh-labs/qgc-mods.git
cd qgc-mods
python3 scripts/install.py
```

The installer copies the panel to `~/.local/share/qgc-mods`, selects it in QGC's settings, and adds the scaling fix to `~/.local/share/applications/qgroundcontrol.desktop` if that file exists. It saves a copy of your QGC settings as `QGroundControl.ini.before-qgc-mods` first.

| Command | Result |
| --- | --- |
| `python3 scripts/install.py --no-map-fix` | Installs the panel only |
| `python3 scripts/install.py --undo` | Puts both settings back |
| `git pull`, then `python3 scripts/install.py` | Updates the panel |

The scaling fix applies when you start QGC from the application menu, not from a terminal.

## Check it before you fly

Use ArduPilot SITL, or the flight controller on USB with the **props off**.

1. Roll right: the horizon tilts down to the left. Pitch up: the horizon moves down.
2. Turn the aircraft: the heading matches QGC's stock compass. Long-press the panel to switch between them.
3. Climb and descend in SITL: the block and arrow match the direction of travel.
4. Check that altitude, speed, battery voltage and distance to home match QGC's own values.
5. Stop SITL or unplug USB: **LINK LOST** appears over the horizon.

## Development

```bash
python3 -m unittest discover tests       # installer tests
pip install pymavlink
python3 tests/fake_vehicle.py --list     # simulated telemetry for checking the display
python3 tests/fake_vehicle.py descent
```

`fake_vehicle.py` sends fixed values to UDP 14550. Do not run it while a real vehicle is connected.

## License

Apache 2.0. The bundled Open Sans font is under the SIL Open Font License ([text](panels/flight-display/fonts/OFL.txt)).
