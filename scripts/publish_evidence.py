#!/usr/bin/env python3
"""Turns the exported xcresult attachments into small, readable JPEGs for review.

usage: publish_evidence.py <exported attachments dir> <output dir>

`xcresulttool export attachments` names files by UUID and describes them in manifest.json;
this restores the human-readable names the UI tests gave their screenshots.
"""
import json
import os
import re
import subprocess
import sys

MAX_WIDTH = 2000


def walk(node, found):
    if isinstance(node, dict):
        if "exportedFileName" in node:
            found.append(node)
        for value in node.values():
            walk(value, found)
    elif isinstance(node, list):
        for value in node:
            walk(value, found)


def pixel_width(path):
    out = subprocess.run(["sips", "-g", "pixelWidth", path], capture_output=True, text=True).stdout
    match = re.search(r"pixelWidth:\s*(\d+)", out)
    return int(match.group(1)) if match else MAX_WIDTH


def main(src, dst):
    os.makedirs(dst, exist_ok=True)
    with open(os.path.join(src, "manifest.json")) as handle:
        manifest = json.load(handle)
    attachments = []
    walk(manifest, attachments)
    written = 0
    for item in attachments:
        exported = os.path.join(src, item["exportedFileName"])
        if not os.path.isfile(exported):
            continue
        is_text = exported.lower().endswith(".txt")
        if not is_text and not exported.lower().endswith((".png", ".jpg", ".jpeg")):
            continue
        name = item.get("suggestedHumanReadableName") or item["exportedFileName"]
        name = re.sub(r"_\d+_[0-9A-Fa-f-]{36}\.\w+$", "", name)
        name = re.sub(r"\.\w+$", "", name)
        name = re.sub(r"[^A-Za-z0-9._ -]+", "", name).strip().replace(" ", "_")
        if is_text:
            with open(exported, errors="replace") as handle:
                text = handle.read()
            with open(os.path.join(dst, name + ".txt"), "w") as handle:
                handle.write(text[:200000])
            written += 1
            continue
        out = os.path.join(dst, name + ".jpg")
        width = min(pixel_width(exported), MAX_WIDTH)
        subprocess.run(["sips", "-s", "format", "jpeg", "-s", "formatOptions", "78",
                        "--resampleWidth", str(width), exported, "--out", out],
                       check=True, capture_output=True)
        written += 1
    print(f"wrote {written} screenshots to {dst}")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
