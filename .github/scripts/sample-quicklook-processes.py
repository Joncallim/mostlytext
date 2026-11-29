#!/usr/bin/env python3
"""Record whole-provider and disposable-child RSS during hosted Finder checks."""

import subprocess
import sys
import time


with open(sys.argv[1], "w", encoding="utf-8") as output:
    output.write("monotonic_seconds\tpid\trss_kib\trole\n")
    output.flush()
    while True:
        now = time.monotonic()
        listing = subprocess.check_output(["/bin/ps", "-axo", "pid=,rss=,args="], text=True)
        for line in listing.splitlines():
            parts = line.strip().split(maxsplit=2)
            if len(parts) != 3:
                continue
            executable = parts[2].split(maxsplit=1)[0]
            if not executable.endswith(("/MostlyTextQuickLook", "/MostlyTextQuickLookWorker")):
                continue
            role = "provider" if executable.endswith("/MostlyTextQuickLook") else (
                "source-child" if "--source-worker" in parts[2] else "worker-parent"
            )
            output.write(f"{now:.3f}\t{parts[0]}\t{parts[1]}\t{role}\n")
        output.flush()
        time.sleep(0.2)
