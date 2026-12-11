#!/usr/bin/env python3
"""files_read.py -- which files the boot read (R) and wrote (W): the bench log's "served sector" lines mapped through
mkcard.py's card.files.  python3 -I files_read.py <log> <card.files>"""
import re
import sys

ranges = []
for l in open(sys.argv[2]):
    name, rs = l.rsplit(" ", 1)[0], l.split()[-1]
    if rs == "-":
        continue
    for r in rs.split():
        a, b = r.split("-")
        ranges.append((int(a), int(b), l.split(" ")[0] if not l.startswith("/<root") else "/<root dir>"))
first = {}
order = []
for l in open(sys.argv[1]):
    m = re.search(r"(served|wrote) sector (\d+) at ([\d.]+) ms", l)
    if not m:
        continue
    kind, lba, t = m.group(1), int(m.group(2)), float(m.group(3))
    name = next((n for a, b, n in ranges if a <= lba <= b), {0: "<MBR>", 2048: "<boot sector>"}.get(lba, "<FAT / other %d>" % lba))
    key = ("W " if kind == "wrote" else "R ") + name
    if key not in first:
        first[key] = [t, 0]
        order.append(key)
    first[key][1] += 1
for n in order:
    print("%10.3f ms  %5d sectors  %s" % (first[n][0], first[n][1], n))
