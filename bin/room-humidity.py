#!/usr/bin/env -S uv run
# /// script
# requires-python = ">=3.11"
# ///
"""Compare each room's relative humidity at two times.

Usage:
    room-humidity.py 10am            # 10am today against now
    room-humidity.py 10am 2:30pm
    room-humidity.py "2026-12-03 10:00" "2026-12-04 10:00"
"""

from __future__ import annotations

import importlib.util
import sys
from datetime import datetime
from pathlib import Path


def _load(name: str):
    path = Path(__file__).resolve().parent / name
    spec = importlib.util.spec_from_file_location(f"_{path.stem.replace('-', '_')}", path)
    module = importlib.util.module_from_spec(spec)
    sys.modules[spec.name] = module
    spec.loader.exec_module(module)
    return module


temps = _load("room-temps.py")
report = temps.report

# Rooms without a humidifier are the control.
ROOMS = {
    "Children's room": ("sensor.0x282c02bfffe3a49e_humidity", True),
    "Master bedroom": ("sensor.master_bedroom_honeywell_thermostat_2nd_floor_humidity", True),
    "Dining room": ("sensor.1st_floor_thermostat_humidity", True),
    "Basement": ("sensor.basement_humidity", True),
    "Guest room": ("sensor.guest_bedroom_humidity", False),
    "Office": ("sensor.office_humidity", False),
    "Outdoor (KFSO)": ("sensor.outdoor_humidity_kfso", False),
}


def at(entity: str, when: datetime) -> float | None:
    """Mean over the 15 minutes before `when`, to smooth sensor jitter."""
    start = when.timestamp() - 15 * 60
    pts = report.query_range(f'hass_sensor_humidity_percent{{entity="{entity}"}}',
                             datetime.fromtimestamp(start, report.TZ), when)
    return sum(v for _, v in pts) / len(pts) if pts else None


def main(argv: list[str]) -> int:
    if not 1 <= len(argv) <= 2:
        print(__doc__, file=sys.stderr)
        return 2
    now = datetime.now(report.TZ)
    try:
        a = temps.parse_when(argv[0], now.date())
        b = temps.parse_when(argv[1], now.date()) if len(argv) == 2 else now
    except ValueError as e:
        print(f"room-humidity: {e}", file=sys.stderr)
        return 2
    print(f"{'':18}{a:%-I:%M %p}  {b:%-I:%M %p}  change")
    for name, (entity, humidifier) in ROOMS.items():
        x, y = at(entity, a), at(entity, b)
        label = name + ("" if humidifier else " *")
        if x is None or y is None:
            print(f"{label:18}no data")
            continue
        print(f"{label:18}{x:6.0f}%  {y:6.0f}%  {round(y) - round(x):+5d}")
    print("* no humidifier")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
