#!/usr/bin/env python3
"""screen.py -- render the bench's ULA screen dump (screen.hex: 6912 lines, one byte each) as a PNG
(256x192, 2x scaled).  python3 -I screen.py screen.hex screen.png"""
import struct
import sys
import zlib

PAL = [(0, 0, 0), (0, 0, 0xD7), (0xD7, 0, 0), (0xD7, 0, 0xD7), (0, 0xD7, 0), (0, 0xD7, 0xD7), (0xD7, 0xD7, 0), (0xD7, 0xD7, 0xD7)]
PALB = [(0, 0, 0), (0, 0, 0xFF), (0xFF, 0, 0), (0xFF, 0, 0xFF), (0, 0xFF, 0), (0, 0xFF, 0xFF), (0xFF, 0xFF, 0), (0xFF, 0xFF, 0xFF)]
m = [int(x, 16) for x in open(sys.argv[1]).read().split()]
rows = []
for y in range(192):
    row = bytearray()
    for x in range(256):
        a = ((y & 0xC0) << 5) | ((y & 7) << 8) | ((y & 0x38) << 2) | (x >> 3)
        bit = (m[a] >> (7 - (x & 7))) & 1
        at = m[6144 + (y >> 3) * 32 + (x >> 3)]
        pal = PALB if at & 0x40 else PAL
        c = pal[(at & 7) if bit else ((at >> 3) & 7)]
        row += bytes(c) * 2
    rows += [row, row]
raw = b"".join(b"\x00" + bytes(r) for r in rows)
def chunk(t, d):
    return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
png = b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", 512, 384, 8, 2, 0, 0, 0)) + \
      chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b"")
open(sys.argv[2], "wb").write(png)
