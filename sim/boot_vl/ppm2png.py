#!/usr/bin/env python3
"""ppm2png.py -- the bench's frame (binary PPM) as a PNG, scaled 1x2 (the core's lines are 2 pixels
wide per 14 MHz sample).  python3 -I ppm2png.py in.ppm out.png"""
import struct
import sys
import zlib

d = open(sys.argv[1], "rb").read()
parts = d.split(b"\n", 3)
w, h = map(int, parts[1].split())
px = parts[3]
rows = []
for y in range(h):
    r = px[y * w * 3:(y + 1) * w * 3]
    rows += [r, r]
raw = b"".join(b"\x00" + r for r in rows)
def chunk(t, c):
    return struct.pack(">I", len(c)) + t + c + struct.pack(">I", zlib.crc32(t + c) & 0xFFFFFFFF)
open(sys.argv[2], "wb").write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, 2 * h, 8, 2, 0, 0, 0))
                              + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))
