#!/usr/bin/env python3
"""Prints a short summary of ArcX crash reports (.ips) so CI can annotate them."""
import glob
import json
import os

paths = sorted(glob.glob(os.path.expanduser("~/Library/Logs/DiagnosticReports/ArcX*.ips")), key=os.path.getmtime)
for path in paths[-3:]:
    try:
        text = open(path, errors="replace").read()
        header, _, body = text.partition("\n")
        report = json.loads(body)
        exc = report.get("exception", {})
        print(f"CRASH {os.path.basename(path)}: {exc.get('type')} {exc.get('signal')} {report.get('asi', '')}"[:600])
        faulting = report.get("faultingThread", 0)
        thread = report["threads"][faulting]
        images = report.get("usedImages", [])
        for frame in thread["frames"][:14]:
            name = frame.get("symbol") or (images[frame["imageIndex"]].get("name") if "imageIndex" in frame else "?")
            print(f"  {name} {frame.get('sourceFile', '')}:{frame.get('sourceLine', '')}"[:300])
    except Exception as error:  # noqa: BLE001
        print(f"CRASH {path}: unreadable ({error})")
