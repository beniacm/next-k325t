#!/usr/bin/env python3
"""mkcard.py -- SD card image for the boot bench: a 64 MB FAT32 card (MBR, one partition at sector
2048) holding the given files in its root, written as a sparse sector list for the VHDL bench.

  python3 -I mkcard.py [--size-mb N] [--spc sectors_per_cluster] <out_dir> <file or directory>...
  (default: 64 MB, 512-byte clusters)

Writes <out_dir>/card.img (the image, for inspection), <out_dir>/card.sectors (one line per non-zero
sector: "<lba> <1024 hex digits>") and <out_dir>/card.expect ("<name> <first lba> <sectors>" per
file; the files are copied onto an empty card, so each is contiguous).  Needs mkfs.fat and mtools.
"""
import os
import struct
import subprocess
import sys

SIZE = 64 * 1024 * 1024
PSTART = 2048


def main():
    global SIZE
    args = sys.argv[1:]
    spc = "1"
    while args and args[0].startswith("--"):
        if args[0] == "--size-mb":
            SIZE = int(args[1]) * 1024 * 1024
        elif args[0] == "--spc":
            spc = args[1]
        args = args[2:]
    out, files = args[0], args[1:]
    os.makedirs(out, exist_ok=True)
    img = os.path.join(out, "card.img")
    part = os.path.join(out, "part.img")
    psize = SIZE - PSTART * 512
    with open(part, "wb") as f:
        f.truncate(psize)
    subprocess.run(["mkfs.fat", "-F", "32", "-S", "512", "-s", spc, "-n", "ZXNEXT", part],
                   check=True, stdout=subprocess.DEVNULL)
    for fn in files:
        if os.path.isdir(fn):          # a directory: copied with its tree, names as they are
            subprocess.run(["mcopy", "-s", "-i", part, fn, "::/"], check=True)
        else:
            subprocess.run(["mcopy", "-i", part, fn, "::/" + os.path.basename(fn).upper()], check=True)
    p = open(part, "rb").read()
    mbr = bytearray(512)
    mbr[446:462] = struct.pack("<BBBBBBBBII", 0, 0, 0, 0, 0x0C, 0, 0, 0, PSTART, psize // 512)
    mbr[510:512] = b"\x55\xAA"
    data = bytes(mbr) + bytes(PSTART * 512 - 512) + p
    open(img, "wb").write(data)
    os.remove(part)
    # FAT32 geometry of the partition
    bps, spc = struct.unpack_from("<HB", p, 11)
    rsv, nfats = struct.unpack_from("<HB", p, 14)
    fatsz = struct.unpack_from("<I", p, 36)[0]
    rootclus = struct.unpack_from("<I", p, 44)[0]
    first_data = PSTART + rsv + nfats * fatsz
    lines = []
    for lba in range(len(data) // 512):
        s = data[lba * 512:(lba + 1) * 512]
        if any(s):
            lines.append("%d %s\n" % (lba, s.hex()))
    open(os.path.join(out, "card.sectors"), "w").writelines(lines)
    # root directory entries (root dir in one cluster on an empty card)
    root = data[(first_data + (rootclus - 2) * spc) * 512:][:spc * 512]
    exp = []
    for i in range(0, len(root), 32):
        e = root[i:i + 32]
        if e[0] == 0:
            break
        if e[0] == 0xE5 or e[11] == 0x0F or e[11] & 0x08:
            continue
        name = e[0:8].decode("latin-1").strip() + ("." + e[8:11].decode("latin-1").strip() if e[8:11].strip() else "")
        clus = (struct.unpack_from("<H", e, 20)[0] << 16) | struct.unpack_from("<H", e, 26)[0]
        size = struct.unpack_from("<I", e, 28)[0]
        exp.append("%s %d %d\n" % (name, first_data + (clus - 2) * spc, (size + 511) // 512))
    open(os.path.join(out, "card.expect"), "w").writelines(exp)
    # every file and directory with its sector ranges (card.files), for reading the bench's logs
    fat_lba = PSTART + rsv
    def nxt(c):
        return struct.unpack_from("<I", data, fat_lba * 512 + 4 * c)[0] & 0x0FFFFFFF
    def chain(c):
        r = []
        while 2 <= c < 0x0FFFFFF8 and len(r) < 1 << 20:
            r.append(c); c = nxt(c)
        return r
    def ranges(cl):
        rs = []
        for c in cl:
            l = first_data + (c - 2) * spc
            if rs and rs[-1][1] == l:
                rs[-1][1] = l + spc
            else:
                rs.append([l, l + spc])
        return " ".join("%d-%d" % (a, b - 1) for a, b in rs)
    files = []
    def walk(clus, path):
        raw = b"".join(data[(first_data + (c - 2) * spc) * 512:(first_data + (c - 1) * spc) * 512] for c in chain(clus))
        lfn = ""
        for i in range(0, len(raw), 32):
            e = raw[i:i + 32]
            if e[0] == 0:
                break
            if e[0] == 0xE5:
                lfn = ""; continue
            if e[11] == 0x0F:
                part = (e[1:11] + e[14:26] + e[28:32]).decode("utf-16-le", "ignore").split("\x00")[0]
                lfn = part + lfn if not (e[0] & 0x40) else part
                continue
            if e[11] & 0x08:
                lfn = ""; continue
            short = e[0:8].decode("latin-1").strip() + ("." + e[8:11].decode("latin-1").strip() if e[8:11].strip() else "")
            name = lfn or short
            lfn = ""
            if short in (".", ".."):
                continue
            c = (struct.unpack_from("<H", e, 20)[0] << 16) | struct.unpack_from("<H", e, 26)[0]
            files.append("%s%s %s\n" % (path, name, ranges(chain(c)) if c else "-"))
            if e[11] & 0x10:
                walk(c, path + name + "/")
    walk(rootclus, "/")
    files.append("/<root dir> %s\n" % ranges(chain(rootclus)))
    open(os.path.join(out, "card.files"), "w").writelines(files)
    print("card: %d non-zero sectors; %s" % (len(lines), " | ".join(x.strip() for x in exp)))


if __name__ == "__main__":
    main()
