#!/usr/bin/env python3
"""
Serial probe & CLI tool for Smart Water Manager (Contract v1.1 §2.6).

Usage:
  python tools/serial_probe.py --port COM6 --seconds 30
  python tools/serial_probe.py --port COM6 --cmd "tare all"
"""

import argparse
import json
import statistics
import sys
import time

try:
    import serial
except ImportError:
    print(
        "ERROR: pyserial is required. Install it with: pip install pyserial",
        file=sys.stderr,
    )
    sys.exit(2)


TANK_NAMES = ("Ground", "Rain", "Recycle")


def format_level(v):
    if v is None or float(v) < 0.0:
        return "UNCAL"
    return f"{float(v):5.1f}%"


def format_dist(d):
    if d is None or float(d) < 0.0:
        return "  MISS"
    return f"{float(d):6.2f}"


def summarize(samples):
    print("\n--- Per-Tank Distance Summary ---")
    for idx, name in enumerate(TANK_NAMES):
        vals = [s[idx] for s in samples if s[idx] is not None and float(s[idx]) >= 0.0]
        total = len(samples)
        if not vals:
            print(f"  {name:8s}: MISSING SENSOR (0/{total} valid reads)")
            continue
        mn = min(vals)
        mx = max(vals)
        med = statistics.median(vals)
        noise = mx - mn
        miss_note = ""
        if len(vals) < total:
            miss_note = f" [MISSING {total - len(vals)}/{total} reads]"
        print(
            f"  {name:8s}: min={mn:6.2f} cm  max={mx:6.2f} cm  "
            f"med={med:6.2f} cm  noise={noise:5.2f} cm  ({len(vals)}/{total} ok){miss_note}"
        )


def stream_swm(ser, seconds):
    print(
        f"{'Time':>8s} | {'Gd(cm)':>6s} {'Rd(cm)':>6s} {'Cd(cm)':>6s} | "
        f"{'G(%)':>6s} {'R(%)':>6s} {'C(%)':>6s} | {'Soil':>5s} {'ds':>2s} {'gp':>5s} {'boot':>4s}"
    )
    print("-" * 82)
    samples = []
    soil_valid_seen = False
    deadline = time.monotonic() + seconds

    while time.monotonic() < deadline:
        raw = ser.readline()
        if not raw:
            continue
        line = raw.decode("utf-8", errors="replace").strip()
        if not line.startswith("SWM "):
            continue
        try:
            payload = json.loads(line[4:])
        except json.JSONDecodeError:
            continue

        d = payload.get("d", [-1, -1, -1])
        lv = payload.get("lv", [-1, -1, -1])
        soil = payload.get("soilRaw", -1)
        if isinstance(soil, (int, float)) and soil >= 0:
            soil_valid_seen = True
        ds = payload.get("ds", 0)
        gp = payload.get("gp", False)
        boot = payload.get("boot", 0)

        d3 = [d[i] if i < len(d) else -1.0 for i in range(3)]
        lv3 = [lv[i] if i < len(lv) else -1.0 for i in range(3)]
        samples.append(d3)

        ts = time.strftime("%H:%M:%S")
        print(
            f"{ts:>8s} | {format_dist(d3[0])} {format_dist(d3[1])} {format_dist(d3[2])} | "
            f"{format_level(lv3[0]):>6s} {format_level(lv3[1]):>6s} {format_level(lv3[2]):>6s} | "
            f"{str(soil):>5s} {str(ds):>2s} {str(gp).lower():>5s} {str(boot):>4s}"
        )

    if samples:
        summarize(samples)
        if not soil_valid_seen:
            print("  Soil    : DISCONNECTED or rail fault (soilRaw < 0 across window)")
    else:
        print("WARNING: No SWM {...} telemetry lines received during capture window.")


def send_cmd(ser, cmd, wait_seconds):
    ser.reset_input_buffer()
    ser.write((cmd.strip() + "\n").encode("utf-8"))
    ser.flush()
    deadline = time.monotonic() + wait_seconds
    while time.monotonic() < deadline:
        raw = ser.readline()
        if not raw:
            continue
        line = raw.decode("utf-8", errors="replace").rstrip("\r\n")
        if line:
            print(line)


def main():
    parser = argparse.ArgumentParser(
        description="Smart Water ESP32 Serial Telemetry & CLI Probe"
    )
    parser.add_argument("--port", default="COM6", help="Serial port (default: COM6)")
    parser.add_argument("--baud", type=int, default=115200, help="Baud rate (default: 115200)")
    parser.add_argument(
        "--seconds",
        type=float,
        default=30.0,
        help="Capture duration in seconds when --cmd is not given (default: 30)",
    )
    parser.add_argument("--cmd", help='Send a single CLI command (e.g. "tare all")')
    parser.add_argument(
        "--cmd-wait",
        type=float,
        default=3.0,
        help="Seconds to read command reply when --cmd is used (default: 3.0)",
    )
    args = parser.parse_args()

    ser = serial.Serial()
    ser.port = args.port
    ser.baudrate = args.baud
    ser.timeout = 0.5
    ser.dtr = False
    ser.rts = False

    try:
        ser.open()
        if args.cmd:
            send_cmd(ser, args.cmd, args.cmd_wait)
        else:
            stream_swm(ser, args.seconds)
    finally:
        if ser.is_open:
            ser.close()


if __name__ == "__main__":
    main()
