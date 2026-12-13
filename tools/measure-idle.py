"""Run with python3 tools/measure-idle.py inside Hyprland after cargo build --release."""

import json
from pathlib import Path
import select
import subprocess
import time


binary = Path(__file__).resolve().parents[1] / "target/release/noctalia-workspace-icons"
options = dict(show_empty=True, empty_count=10, workspace_names={}, scratchpad_label="Scratchpad",
               number_animation_duration=120)
with subprocess.Popen([binary, "observe", json.dumps(options)], stdout=subprocess.PIPE, bufsize=0) as observer:
    try:
        if not select.select([observer.stdout], [], [], 5)[0]:
            raise SystemExit("Timed out waiting for the first workspace snapshot.")
        snapshot = json.loads(observer.stdout.readline())
        if snapshot["error"]:
            raise SystemExit("No Hyprland snapshot. Run this in a Hyprland session.")
        # Ticks follow each snapshot for a second; sample only once they stop.
        while select.select([observer.stdout], [], [], 1.5)[0]:
            if observer.stdout.readline().strip() != b"true":
                raise SystemExit("The workspace state changed. Repeat with the bar at rest.")
        proc = Path(f"/proc/{observer.pid}")
        # The observer has one thread. schedstat reports its scheduled CPU time in ns.
        def cpu_ns():
            return int((proc / "schedstat").read_text().split()[0])

        start = time.monotonic_ns()
        cpu_start = cpu_ns()
        rss = []
        for i in range(11):
            delay = max(0, (start + i * 1_000_000_000 - time.monotonic_ns()) / 1e9)
            if select.select([observer.stdout], [], [], delay)[0]:
                raise SystemExit("The workspace state changed. Repeat with the bar at rest.")
            fields = (proc / "smaps_rollup").read_text().splitlines()
            rss.append(int(next(row.split()[1] for row in fields if row.startswith("Rss:"))))
        cpu = cpu_ns() - cpu_start
        elapsed = time.monotonic_ns() - start
        print(f"{len(snapshot['rows'])} pills; {elapsed / 1e9:.2f} s at rest; "
              f"{max(rss) / 1024:.2f} MiB peak sampled RSS; "
              f"{cpu / 1e6:.2f} ms CPU ({100 * cpu / elapsed:.3f}% of one core).")
    finally:
        observer.terminate()
