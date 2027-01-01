# Flight display

![Day](screenshots/day.png)
![Night](screenshots/night.png)

Simulated data, in QGroundControl 5.1.5.

## Day and night

The panel follows **Color Scheme** in QGC's settings: Outdoor is day, Indoor is night. The map and video keep their own brightness. For a darker map, use a dark map type such as Mapbox Dark (needs a token).

## What it shows

| Item | Notes |
| --- | --- |
| Climb / descent | Blue and up for climb, orange and down for descent. Below 0.15 m/s it shows LEVEL. The arrow is full length at 3 m/s. In ft/s or m/s, following the altitude unit. |
| Home marker (H) | Sits on the compass tape. It stays at the edge with an arrow when home is off to one side, and moves above the heading box when you point at home. |
| LOW BATT | Appears when the flight controller reports low battery, or at 20% or less. |
| TIME | Counts from arming. Shows `--` if the panel was loaded after the vehicle armed. |
| VTX | Video transmitter temperature, from an EMAX Wyvern Link with [this script](../../wyvern/). Hidden until it first answers. |
| LINK LOSS | MAVLink packets lost, as counted by QGC. |
| GIMBAL | Pitch. Hidden when no gimbal is connected. |

Missing data shows as `--`. Altitude is the exception: QGC reports 0 until it receives a position.

When the window is narrow or the video window is large, status fields drop off from the right.

## Adjusting it

The settings at the top of `FlightDisplay.qml` are the climb scale, level band, low battery percentage, video transmitter warning temperature and address, and whether to hide QGC's own values bar. Edit the file here, run the installer again, and restart QGC.

## Notes for maintainers

- **Never call `getFact()` from the panel.** The script engine takes ownership of the returned object and frees it, which crashes QGC (`free(): invalid pointer`). Use properties such as `vehicle.groundSpeed`.
- The status bar finds its position through three names inside QGC's own files: `bottomRightRowLayout`, `_pipView` and `factValueGrid`. If an update renames the first, the bar shrinks to the width of the flight display.
- To go back to a stock panel without the installer, long-press the panel and pick one.
