import glob
import json
import os
import select
import subprocess
import sys
import time

DONGLE = "HID_ID=0003:00001038:000012C2"
ON_SINK, ON_SOURCE, OFF_SINK, OFF_SOURCE = sys.argv[1:5]


def dongle():
    for d in glob.glob("/sys/class/hidraw/*"):
        with open(f"{d}/device/uevent") as f:
            if DONGLE in f.read().splitlines():
                return f"/dev/{os.path.basename(d)}"
    return None


# headsetcontrol reads an off headset as charging; byte 1 is 0x01 only while it is on.
def headset_on():
    path = dongle()
    if path is None:
        return False
    fd = os.open(path, os.O_RDWR)
    try:
        os.write(fd, bytes([0x00, 0x20]) + bytes(30))
        if not select.select([fd], [], [], 1)[0]:
            return None
        reply = os.read(fd, 64)
        # Volume-wheel reports can arrive instead.
        if reply[0] != 0xAA:
            return None
        return reply[1] == 0x01
    finally:
        os.close(fd)


def set_default(kind, name):
    subprocess.run(
        ["pw-metadata", "0", f"default.configured.audio.{kind}", json.dumps({"name": name}), "Spa:String:JSON"],
        stdout=subprocess.DEVNULL,
        check=False,
    )


last = headset_on()
while True:
    time.sleep(5)
    now = headset_on()
    if now is None or now == last:
        continue
    if last is not None:
        print("headset", "on" if now else "off", flush=True)
        set_default("sink", ON_SINK if now else OFF_SINK)
        set_default("source", ON_SOURCE if now else OFF_SOURCE)
    last = now
