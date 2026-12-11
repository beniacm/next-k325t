#!/usr/bin/env python3
"""capture_check.py FRAME.png [expect_h]: the HDMI_TEST=2 pattern in a captured frame.
Left half (x < 360): single-pixel columns, even x white.  Right half: single-line stripes, even line white.
Prints: frame size; columns: how many neighbour pairs in the left half have contrast >= 80 % (of the
black-white range), the minimum contrast and whether the phase is right; rows: the same for the right half.
1:1 = every neighbour pair >= 80 % in both halves and the frame size equals the source."""
import struct, sys, zlib

def rd(p):
    d = open(p, 'rb').read(); i = 8; idat = b''
    while i < len(d):
        n = struct.unpack('>I', d[i:i + 4])[0]; t = d[i + 4:i + 8]; c = d[i + 8:i + 8 + n]; i += 12 + n
        if t == b'IHDR':
            w, h = struct.unpack('>II', c[:8])
        if t == b'IDAT':
            idat += c
    raw = zlib.decompress(idat); st = w * 3 + 1; rows = []; prev = bytearray(w * 3)
    for y in range(h):
        f = raw[y * st]; L = bytearray(raw[y * st + 1:(y + 1) * st])
        for x in range(len(L)):
            a = L[x - 3] if x >= 3 else 0; b = prev[x]; c = prev[x - 3] if x >= 3 else 0
            if f == 1: L[x] = (L[x] + a) & 255
            elif f == 2: L[x] = (L[x] + b) & 255
            elif f == 3: L[x] = (L[x] + (a + b) // 2) & 255
            elif f == 4:
                pp = a + b - c; pa, pb, pc = abs(pp - a), abs(pp - b), abs(pp - c)
                L[x] = (L[x] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(L); prev = L
    return w, h, rows

w, h, rows = rd(sys.argv[1])
lum = [[(r[3 * x] + r[3 * x + 1] + r[3 * x + 2]) / 3 for x in range(w)] for r in rows]
half = w // 2
col = [sum(lum[y][x] for y in range(h)) / h for x in range(half)]
row = [sum(lum[y][x] for x in range(half, w)) / (w - half) for y in range(h)]
def stat(v, name):
    lo, hi = min(v), max(v); rng = (hi - lo) or 1
    con = [abs(v[i + 1] - v[i]) / rng for i in range(len(v) - 1)]
    good = sum(1 for c in con if c >= 0.8)
    phase = all((v[i] > (lo + hi) / 2) == (i % 2 == 0) for i in range(len(v)))
    print("%s: %d values, black %.0f white %.0f, neighbour pairs >= 80%%: %d of %d, min contrast %.0f%%, phase %s"
          % (name, len(v), lo, hi, good, len(con), 100 * min(con), "ok" if phase else "WRONG"))
    return good == len(con) and phase
print("frame %dx%d" % (w, h))
ok = stat(col, "columns (left half)") & stat(row, "lines (right half)")
exp_h = int(sys.argv[2]) if len(sys.argv) > 2 else None
if exp_h:
    ok &= (h == exp_h and w == 720)
print("1:1" if ok else "NOT 1:1")
sys.exit(0 if ok else 1)
