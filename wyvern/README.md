# Wyvern Link temperature

Shows the EMAX Wyvern Link's temperature in the flight display's status bar, as **VTX**.

The Wyvern shares two readings, camera processor and video radio, as a small read-only page on its WFB-ng tunnel address. The panel reads it every 2 seconds and shows the hotter one.

## Before you start

- The WFB-ng tunnel works: `ssh root@10.5.0.10` connects.
- Disarmed, props off, fan on the unit.

## Install

From this repo, on the ground station. Each command asks for the Wyvern's root password once.

```bash
ssh root@10.5.0.10 'cat > /tmp/t.sh && sh /tmp/t.sh' < wyvern/temp-share.sh
```

It should end with `Working: {"soc":46,"radio":39}`. If the unit lacks something it needs, it stops without changing anything.

Then check from the ground station:

```bash
curl http://10.5.0.10:8077/cgi-bin/temp
```

Close QGroundControl, run `python3 scripts/install.py` to update the panel, and start QGroundControl again. Power-cycle the Wyvern once to confirm that the page comes back by itself.

## Turn it off

```bash
ssh root@10.5.0.10 'cat > /tmp/t.sh && sh /tmp/t.sh undo' < wyvern/temp-share.sh
```

This stops the page and removes it from startup. Two small unused files stay in `/etc/vtx-temp`.

## Reading it

| Cell | Meaning |
| --- | --- |
| No VTX cell | The Wyvern has not answered since the panel loaded |
| `VTX 46 °C` | Hotter of the two sensors |
| `VTX HOT`, red | 80 °C or more. This is a starting guess, not an EMAX limit. Change `vtxHotTemp` in `FlightDisplay.qml`. |
| `VTX --` | No answer for 5 seconds |

## Security

SSH is used only to install. The page has no password, but it holds only the two temperatures and accepts no commands. Over the air it is covered by WFB-ng encryption.

## What it changes on the Wyvern

- Adds `/etc/vtx-temp/` with the page and a start script
- Adds one line to `/etc/rc.local`, above `exit 0`
