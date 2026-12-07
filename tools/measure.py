#!/usr/bin/env python3
"""Measures Mejournal without showing anything on screen.

Starts the app in its background mode over a year of sample entries, and reports how long the
first frame took and what the app settles at in memory. Nothing is opened, focused or written
outside a temporary folder.

usage: tools/measure.py <Mejournal.app> [runs]
"""
import json
import os
import pathlib
import re
import statistics
import subprocess
import sys
import tempfile
import time

app = pathlib.Path(sys.argv[1]).resolve()
runs = int(sys.argv[2]) if len(sys.argv) > 2 else 7
binary = app / "Contents" / "MacOS" / "Mejournal"

sentences = ["早上被楼上的电钻吵醒，索性起来把攒了一周的碗洗了。", "下午去了一趟菜市场，买了三斤橘子。老板说今年的橘子甜，确实甜。",
             "晚上想写点东西，坐下来又不知道写什么。就这样吧。", "下班路上去了海边。风比想象里大，外套被吹得啪啪响。",
             "跑步五公里，最后一公里差点放弃，靠一首很吵的歌撑过去。", "给阳台的薄荷换了盆，根已经长满了旧盆。原来它一直在将就。"]


def seed(root):
    """A year of days, about as many words on each as a person writes on an ordinary day."""
    import datetime
    today = datetime.date(2026, 12, 7)
    folder = root / "entries"
    folder.mkdir(parents=True)
    for back in range(365):
        day = today - datetime.timedelta(days=back)
        body = "".join(f"<p>{sentences[(back + part) % len(sentences)]}</p>" for part in range(back % 4 + 1))
        (folder / f"{day.isoformat()}.json").write_text(json.dumps({"date": day.isoformat(), "body": body}, ensure_ascii=False), encoding="utf-8")
    return 365


def cpu_seconds(pid):
    """Processor time used so far, read from the system's own accounting."""
    text = subprocess.run(["ps", "-o", "cputime=", "-p", str(pid)], capture_output=True, text=True).stdout.strip()
    parts = [float(piece) for piece in text.split(":")]
    return sum(part * 60 ** power for power, part in enumerate(reversed(parts)))


def one_run():
    with tempfile.TemporaryDirectory() as temporary:
        folder = pathlib.Path(temporary)
        entries = seed(folder / "diary")
        marker = folder / "marker"
        environment = dict(os.environ, MEJOURNAL_DATA_DIR=str(folder / "diary"), MEJOURNAL_BACKGROUND="1",
                           MEJOURNAL_LAUNCH_MARKER=str(marker))
        started = time.time()
        process = subprocess.Popen([str(binary)], env=environment)
        limit = time.time() + 20
        while not marker.exists() and time.time() < limit:
            time.sleep(0.001)
        if not marker.exists():
            process.kill()
            process.wait(timeout=10)
            raise SystemExit("the app never reported its first frame")
        lines = marker.read_text().split("\n")
        from_exec = float(re.search(r"clock ([\d.]+)", "\n".join(lines)).group(1)) - started
        from_main = float(re.search(r"main ([\d.]+)", "\n".join(lines)).group(1))
        time.sleep(2)

        report = subprocess.run(["footprint", "-p", str(process.pid)], capture_output=True, text=True).stdout
        found = re.search(r"Footprint:\s*([\d.]+)\s*(\w+)", report)
        if found is None:
            process.kill()
            raise SystemExit("could not read the footprint:\n" + report)
        footprint = float(found.group(1)) * {"B": 1 / 1048576, "KB": 1 / 1024, "MB": 1, "GB": 1024}[found.group(2)]
        resident = int(subprocess.run(["ps", "-o", "rss=", "-p", str(process.pid)], capture_output=True, text=True).stdout.strip()) / 1024
        used = cpu_seconds(process.pid)
        time.sleep(5)
        idle = (cpu_seconds(process.pid) - used) / 5 * 100
        # Measured while it ran; there is nothing for it to finish.
        process.kill()
        process.wait(timeout=10)
        return entries, from_exec * 1000, from_main, footprint, resident, idle


results = [one_run() for _ in range(runs)]
entries, exec_ms, main_ms, footprint, resident, idle = zip(*results)


def spread(values, digits=1):
    return f"{statistics.median(values):.{digits}f} (fastest {min(values):.{digits}f}, slowest {max(values):.{digits}f})"


print(f"{runs} launches over {entries[0]} entries, each in its own process")
print(f"first frame, from starting the process: {spread(exec_ms)} ms")
print(f"first frame, from main():               {spread(main_ms)} ms")
print(f"memory, physical footprint:             {spread(footprint)} MB")
print(f"memory, resident set:                   {spread(resident)} MB")
print(f"processor while idle:                   {spread(idle, 2)} %")
