#!/usr/bin/env python3
"""Extract release notes for a specific version from docs/changelog.md."""
import os
import sys

if len(sys.argv) != 2:
    sys.stderr.write("Usage: extract-changelog.py <version>\n")
    sys.exit(2)

version = sys.argv[1].strip()
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
path = os.path.join(root, "docs", "changelog.md")

with open(path, encoding="utf-8") as fh:
    lines = fh.read().splitlines()

header = f"## {version}"
collecting = False
out = []
for line in lines:
    if line.strip() == header:
        collecting = True
        continue
    if collecting:
        if line.startswith("## "):
            break
        out.append(line)

body = "\n".join(out).strip()
if not body:
    sys.stderr.write(f"No section '{header}' found in docs/changelog.md\n")
    sys.exit(1)

print(body)
