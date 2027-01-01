#!/usr/bin/env python3
"""Send simulated telemetry to QGroundControl over MAVLink (UDP 14550).

This is for looking at the panel, not for testing flight behavior. Use ArduPilot SITL for that.

    pip install pymavlink
    python3 tests/fake_vehicle.py climb
    python3 tests/fake_vehicle.py --list

Any value can be overridden:  fake_vehicle.py climb --set roll=-40 --set heading=5
"""
import argparse
import math
import os
import time

os.environ["MAVLINK20"] = "1"  # battery charge state and gimbal messages need MAVLink 2

from pymavlink import mavutil  # noqa: E402

mav = mavutil.mavlink

BASE = dict(roll=12.0, pitch=6.0, heading=247.0, speed=6.3, alt=42.0, climb=1.0,
            volts=14.9, percent=62, used=820, amps=11.2, charge=mav.MAV_BATTERY_CHARGE_STATE_OK,
            throttle=46, home_bearing=292.0, home_distance=118.0, gimbal=None, battery=True,
            position=True, arm_after=4, silent_after=None)

SCENARIOS = {
    "climb": {},
    "level": dict(climb=0.05, roll=0, pitch=0),
    "descent": dict(climb=-2.2, roll=-20, pitch=-8),
    "fast_descent": dict(climb=-9.0),
    "low_battery": dict(volts=13.8, percent=14, charge=mav.MAV_BATTERY_CHARGE_STATE_LOW),
    "gimbal": dict(gimbal=-35.0),
    "heading_home": dict(heading=300.0),
    "home_behind": dict(heading=100.0),
    "north": dict(heading=359.7, home_bearing=20.0),
    "extremes": dict(roll=170, pitch=-75, speed=44.0, alt=2950.0, climb=14.4, used=12500,
                     amps=128.4, home_distance=5400.0),
    "no_battery_or_gps": dict(battery=False, position=False),
    "link_lost": dict(silent_after=12),
}


def offset(lat, lon, bearing, distance):
    b = math.radians(bearing)
    return (lat + distance * math.cos(b) / 111320.0,
            lon + distance * math.sin(b) / (111320.0 * math.cos(math.radians(lat))))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("scenario", nargs="?", default="climb", choices=sorted(SCENARIOS))
    ap.add_argument("--list", action="store_true", help="list the scenarios and exit")
    ap.add_argument("--set", action="append", default=[], metavar="NAME=VALUE")
    ap.add_argument("--target", default="udpout:127.0.0.1:14550")
    ap.add_argument("--seconds", type=float, default=0, help="stop after this long (0 = keep going)")
    args = ap.parse_args()
    if args.list:
        print("\n".join(SCENARIOS))
        return
    s = {**BASE, **SCENARIOS[args.scenario]}
    for item in args.set:
        name, value = item.split("=", 1)
        if name not in s:
            ap.error(f"unknown value: {name}")
        s[name] = float(value)

    link = mavutil.mavlink_connection(args.target, source_system=1, source_component=1)
    m = link.mav
    lat, lon = 30.0, -45.0     # mid-Atlantic, so the map is plain
    home = offset(lat, lon, s["home_bearing"], s["home_distance"])
    start, last_beat = time.time(), 0.0

    while not args.seconds or time.time() - start < args.seconds:
        now = time.time()
        ms = int((now - start) * 1000)
        if s["silent_after"] and now - start > s["silent_after"]:
            time.sleep(0.2)
            continue

        if now - last_beat >= 1.0:
            last_beat = now
            flying = now - start >= s["arm_after"]
            armed = mav.MAV_MODE_FLAG_SAFETY_ARMED if flying else 0
            m.heartbeat_send(mav.MAV_TYPE_QUADROTOR, mav.MAV_AUTOPILOT_GENERIC, armed, 0, mav.MAV_STATE_ACTIVE)
            m.extended_sys_state_send(0, mav.MAV_LANDED_STATE_IN_AIR if flying else mav.MAV_LANDED_STATE_ON_GROUND)
            if s["battery"]:
                cells = [int(s["volts"] * 1000 / 4)] * 4 + [65535] * 6
                m.battery_status_send(0, mav.MAV_BATTERY_FUNCTION_ALL, mav.MAV_BATTERY_TYPE_LIPO, 32767, cells,
                                      int(s["amps"] * 100), int(s["used"]), -1, int(s["percent"]),
                                      charge_state=int(s["charge"]))
            if s["position"]:
                m.gps_raw_int_send(ms * 1000, 3, int(lat * 1e7), int(lon * 1e7), 300000, 80, 120, 0, 0, 14)
                m.home_position_send(int(home[0] * 1e7), int(home[1] * 1e7), 300000, 0, 0, 0, [1, 0, 0, 0], 0, 0, 0)

        m.attitude_send(ms, math.radians(s["roll"]), math.radians(s["pitch"]), math.radians((s["heading"] + 180) % 360 - 180), 0, 0, 0)
        m.vfr_hud_send(s["speed"], s["speed"], int(round(s["heading"])) % 360, int(s["throttle"]), 300 + s["alt"], s["climb"])
        if s["position"]:
            m.global_position_int_send(ms, int(lat * 1e7), int(lon * 1e7), int((300 + s["alt"]) * 1000), int(s["alt"] * 1000),
                                       0, 0, int(-s["climb"] * 100), int(s["heading"] * 100) % 36000)
        if s["gimbal"] is not None:
            flags = mav.GIMBAL_DEVICE_FLAGS_ROLL_LOCK | mav.GIMBAL_DEVICE_FLAGS_PITCH_LOCK
            p = math.radians(s["gimbal"]) / 2
            m.gimbal_manager_information_send(ms, 0, 1, -0.5, 0.5, -1.57, 0.5, -3.14, 3.14)
            m.gimbal_manager_status_send(ms, flags, 1, 0, 0, 0, 0)
            m.gimbal_device_attitude_status_send(0, 0, ms, flags, [math.cos(p), 0, math.sin(p), 0], 0, 0, 0, 0,
                                                 gimbal_device_id=1)

        while True:
            msg = link.recv_msg()
            if msg is None:
                break
            kind = msg.get_type()
            if kind == "MISSION_REQUEST_LIST":
                m.mission_count_send(msg.get_srcSystem(), msg.get_srcComponent(), 0, msg.mission_type)
            elif kind == "PARAM_REQUEST_LIST":
                m.param_value_send(b"FAKE_PARAM", 1.0, mav.MAV_PARAM_TYPE_REAL32, 1, 0)
            elif kind == "COMMAND_LONG":
                m.command_ack_send(msg.command, mav.MAV_RESULT_UNSUPPORTED)
        time.sleep(0.05)


if __name__ == "__main__":
    main()
