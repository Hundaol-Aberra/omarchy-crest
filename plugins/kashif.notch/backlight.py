"""Read hardware backlight changes, including direct keyboard adjustments."""
import select
import subprocess
from pathlib import Path

device = subprocess.check_output(["omarchy-hw-display"], text=True).strip()
base = Path("/sys/class/backlight") / device
maximum = int((base / "max_brightness").read_text())
previous = None
with (base / "actual_brightness").open() as events, (base / "brightness").open() as level:
    poll = select.poll()
    poll.register(events, select.POLLPRI)
    while True:
        events.seek(0)
        events.read()
        level.seek(0)
        value = (100 * int(level.read()) + maximum // 2) // maximum
        if value != previous:
            print(value, flush=True)
            previous = value
        # Periodic fallback for drivers without sysfs change events.
        poll.poll(750)
