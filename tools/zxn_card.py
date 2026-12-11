#!/usr/bin/env python3
"""zxn_card.py -- the SD card image of the Next-compatible core: an image FILE that the Linux module
serves to the core (m65io, core id 6).  Built from a source directory (a distribution tree, a copy of
an existing card, or a distribution with one's own files copied over it); nothing of the content is
part of this repository.

  python3 -I zxn_card.py build <source dir> <out.img> [--size-mb N] [--cluster-kb K] [--label NAME]
                               [--overlay <dir>]... [--exclude <path>]...
  python3 -I zxn_card.py files <img>           every file / directory with its sector ranges
  python3 -I zxn_card.py check <img>           exit 1 if a file is fragmented (or the image is not ours)

build: an MBR with one FAT32 partition (type 0x0C, LBA 2048 .. end), formatted with mkfs.fat and
filled with mtools; the file is sparse (unused space takes no disk).  The overlays are copied after
the source, file by file (a file of the same path is replaced: delete first, then copy).  Every file
is written once onto an empty file system, so each is contiguous; `check` verifies that afterwards
(the boot ROM reads TBBLUE.FW sector by sector, NextZXOS mounts disk images such as .P3D files only
when they are unfragmented).  Default size 1024 MB, cluster size as mkfs.fat chooses.  Files and
directories whose name starts with '.' (e.g. .git) are not copied, nor the --exclude paths (relative
to the source or an overlay, any case; e.g. TBBLUE.TBU: without it the firmware's core updater cannot
run, and this board's configuration flash is not the core's).  File times are kept (mcopy -m).

Needs mkfs.fat (dosfstools >= 4.2: --offset) and mtools.
Copyright (C) 2026 next-k325t contributors
SPDX-License-Identifier: GPL-3.0-or-later
"""
import os
import struct
import subprocess
import sys

PSTART = 2048


def run(cmd):
    env = dict(os.environ, MTOOLS_SKIP_CHECK="1", MTOOLS_NO_VFAT="0")
    r = subprocess.run(cmd, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    if r.returncode:
        sys.exit("failed (%d): %s\n%s" % (r.returncode, " ".join(cmd), r.stdout))
    return r.stdout


def mpath(img):
    return "%s@@%d" % (img, PSTART * 512)


def entries(d):
    return sorted(e for e in os.listdir(d) if not e.startswith("."))


EXCLUDE = set()


def copy_tree(img, src, dst, replace=False):
    """copy src/* to ::dst/ (dst '' = root) entry by entry: directories made, files copied"""
    for e in entries(src):
        p = os.path.join(src, e)
        t = dst + "/" + e
        if t.lstrip("/").lower() in EXCLUDE:
            print("  excluded: " + t)
            continue
        if os.path.isdir(p):
            r = subprocess.run(["mmd", "-i", mpath(img), "::" + t], env=dict(os.environ, MTOOLS_SKIP_CHECK="1"),
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
            if r.returncode and not replace:      # (an overlay's directory usually exists already)
                sys.exit("mmd %s: %s" % (t, r.stdout))
            copy_tree(img, p, t, replace)
        elif os.path.isfile(p):
            if replace:
                subprocess.run(["mdel", "-i", mpath(img), "::" + t], env=dict(os.environ, MTOOLS_SKIP_CHECK="1"),
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            run(["mcopy", "-m", "-o", "-i", mpath(img), p, "::" + t])


def build(src, out, size_mb, cluster_kb, label, overlays):
    if not os.path.isdir(src):
        sys.exit("not a directory: " + src)
    size = size_mb * 1024 * 1024
    if os.path.exists(out):
        os.remove(out)
    with open(out, "wb") as f:
        f.truncate(size)
    psize = size // 512 - PSTART
    cmd = ["mkfs.fat", "-F", "32", "-S", "512", "--offset", str(PSTART), "-n", label[:11].upper()]
    if cluster_kb:
        cmd += ["-s", str(cluster_kb * 2)]
    run(cmd + [out, str(psize // 2)])          # block count in KB
    mbr = bytearray(512)
    mbr[446:462] = struct.pack("<BBBBBBBBII", 0, 0, 0, 0, 0x0C, 0, 0, 0, PSTART, psize)
    mbr[440:444] = os.urandom(4)
    mbr[510:512] = b"\x55\xAA"
    with open(out, "r+b") as f:
        f.write(mbr)
    copy_tree(out, src, "")
    for o in overlays:
        copy_tree(out, o, "", replace=True)
    bad = check(out, quiet=True)
    print("%s: %d MB, %d files, %d fragmented" % (out, size_mb, len(walk(out)[0]), len(bad)))
    for b in bad:
        print("  fragmented: " + b)
    return 1 if bad else 0


class Fat:
    def __init__(self, img):
        self.f = open(img, "rb")
        mbr = self.sec(0)
        if mbr[510:512] != b"\x55\xAA" or mbr[450] not in (0x0B, 0x0C):
            sys.exit("%s: no FAT32 partition in the first MBR entry" % img)
        self.p0 = struct.unpack_from("<I", mbr, 454)[0]
        b = self.sec(self.p0)
        self.spc = b[13]
        rsv, nfats = struct.unpack_from("<HB", b, 14)
        fatsz = struct.unpack_from("<I", b, 36)[0]
        self.root = struct.unpack_from("<I", b, 44)[0]
        self.fat = self.p0 + rsv
        self.data = self.fat + nfats * fatsz

    def sec(self, lba, n=1):
        self.f.seek(lba * 512)
        return self.f.read(512 * n)

    def nxt(self, c):
        return struct.unpack_from("<I", self.sec(self.fat + c * 4 // 512), (c * 4) % 512)[0] & 0x0FFFFFFF

    def chain(self, c):
        r = []
        while 2 <= c < 0x0FFFFFF8 and len(r) < 1 << 22:
            r.append(c)
            c = self.nxt(c)
        return r

    def lba(self, c):
        return self.data + (c - 2) * self.spc


def ranges(fs, cl):
    rs = []
    for c in cl:
        a = fs.lba(c)
        if rs and rs[-1][1] == a:
            rs[-1][1] = a + fs.spc
        else:
            rs.append([a, a + fs.spc])
    return rs


def walk(img):
    """[(path, is_dir, size, [[first lba, end lba), ...])], root ranges"""
    fs = Fat(img)
    out = []

    def rec(clus, path):
        raw = b"".join(fs.sec(fs.lba(c), fs.spc) for c in fs.chain(clus))
        lfn = ""
        for i in range(0, len(raw), 32):
            e = raw[i:i + 32]
            if e[0] == 0:
                break
            if e[0] == 0xE5:
                lfn = ""
                continue
            if e[11] == 0x0F:
                part = (e[1:11] + e[14:26] + e[28:32]).decode("utf-16-le", "ignore").split("\x00")[0]
                lfn = part + lfn if not (e[0] & 0x40) else part
                continue
            if e[11] & 0x08:
                lfn = ""
                continue
            short = e[0:8].decode("latin-1").rstrip()
            if e[8:11].strip():
                short += "." + e[8:11].decode("latin-1").rstrip()
            name, lfn = lfn or short, ""
            if short in (".", ".."):
                continue
            c = (struct.unpack_from("<H", e, 20)[0] << 16) | struct.unpack_from("<H", e, 26)[0]
            isdir = bool(e[11] & 0x10)
            size = struct.unpack_from("<I", e, 28)[0]
            out.append((path + name, isdir, size, ranges(fs, fs.chain(c)) if c else []))
            if isdir and c:
                rec(c, path + name + "/")

    rec(fs.root, "/")
    return out, ranges(fs, fs.chain(fs.root))


def files(img):
    fl, root = walk(img)
    for p, isdir, size, rs in fl:
        print("%s %s" % (p + ("/" if isdir else ""), " ".join("%d-%d" % (a, b - 1) for a, b in rs) or "-"))
    print("/<root dir> %s" % " ".join("%d-%d" % (a, b - 1) for a, b in root))


def check(img, quiet=False):
    fl, _ = walk(img)
    bad = [p for p, isdir, size, rs in fl if not isdir and len(rs) > 1]
    if not quiet:
        for b in bad:
            print("fragmented: " + b)
        print("%d files, %d fragmented" % (sum(1 for x in fl if not x[1]), len(bad)))
    return bad


def main():
    a = sys.argv[1:]
    if not a or a[0] not in ("build", "files", "check"):
        sys.exit(__doc__)
    if a[0] == "files":
        files(a[1])
        return 0
    if a[0] == "check":
        return 1 if check(a[1]) else 0
    size, ckb, label, ov, pos = 1024, 0, "NEXTCARD", [], []
    i = 1
    while i < len(a):
        if a[i] == "--size-mb":
            size = int(a[i + 1]); i += 2
        elif a[i] == "--cluster-kb":
            ckb = int(a[i + 1]); i += 2
        elif a[i] == "--label":
            label = a[i + 1]; i += 2
        elif a[i] == "--overlay":
            ov.append(a[i + 1]); i += 2
        elif a[i] == "--exclude":
            EXCLUDE.add(a[i + 1].strip("/").lower()); i += 2
        else:
            pos.append(a[i]); i += 1
    if len(pos) != 2:
        sys.exit(__doc__)
    return build(pos[0], pos[1], size, ckb, label, ov)


if __name__ == "__main__":
    sys.exit(main())
