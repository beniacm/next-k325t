#!/bin/bash
# test_zxn_card.sh -- zxn_card.py: build an image from a generated tree, read every file back (md5),
# check reports no fragment; control: a deliberately fragmented file must make `check` fail.
#   tools/test_zxn_card.sh <work dir>      exit 0 = all PASS
set -u
T="$(cd "$(dirname "$0")" && pwd)/zxn_card.py"
W="${1:?work dir}"; rm -rf "$W"; mkdir -p "$W/src/sub dir/deeper" "$W/ov/sub dir" "$W/back"
fail=0
head -c 300000 /dev/urandom > "$W/src/TBBLUE.FW"
head -c 5000 /dev/urandom > "$W/src/sub dir/Mixed Case Name.txt"
head -c 70000 /dev/urandom > "$W/src/sub dir/deeper/disk.p3d"
echo old > "$W/src/sub dir/config.ini"; echo new > "$W/ov/sub dir/config.ini"
mkdir -p "$W/src/.git"; echo x > "$W/src/.git/HEAD"
python3 -I "$T" build "$W/src" "$W/c.img" --size-mb 64 --cluster-kb 1 --overlay "$W/ov" > "$W/build.txt" || fail=1
MTOOLS_SKIP_CHECK=1 mcopy -s -m -i "$W/c.img@@1048576" '::*' "$W/back/" 2>/dev/null
cp -a "$W/src/." "$W/expect"; rm -rf "$W/expect/.git"; cp "$W/ov/sub dir/config.ini" "$W/expect/sub dir/"
if diff -r "$W/expect" "$W/back" > /dev/null; then echo "PASS content (overlay replaced config.ini, .git skipped)"; else echo "FAIL content"; fail=1; fi
if python3 -I "$T" check "$W/c.img" > /dev/null; then echo "PASS check: no fragment"; else echo "FAIL check"; fail=1; fi
python3 -I "$T" files "$W/c.img" | grep -q "^/TBBLUE.FW [0-9]*-[0-9]*$" && echo "PASS files: TBBLUE.FW in one range" || { echo "FAIL files"; fail=1; }
python3 -I "$T" build "$W/src" "$W/x.img" --size-mb 64 --exclude "SUB DIR/deeper/disk.p3d" --exclude TBBLUE.FW > /dev/null || fail=1
L=$(python3 -I "$T" files "$W/x.img")
if ! grep -q "disk.p3d\|TBBLUE.FW" <<< "$L" && grep -q "Mixed Case Name.txt" <<< "$L"; then echo "PASS exclude (any case)"; else echo "FAIL exclude"; fail=1; fi
# control: the FAT chain of the last multi-cluster file is cut after one of its clusters and continued in
# a free cluster far away (a fragmented file; its data is not looked at)
python3 -I - "$W/c.img" <<'PY'
import struct, sys
f = open(sys.argv[1], "r+b")
f.seek(2048 * 512); b = f.read(512)
spc = b[13]; rsv, nf = struct.unpack_from("<HB", b, 14); fsz = struct.unpack_from("<I", b, 36)[0]
fat = (2048 + rsv) * 512
f.seek(fat); t = bytearray(f.read(fsz * 512))
n = len(t) // 4
cl = [c for c in range(2, n) if struct.unpack_from("<I", t, 4 * c)[0] & 0x0FFFFFFF == c + 1]
c0 = max(cl)                       # a cluster inside the last multi-cluster file written
far = n - 10
struct.pack_into("<I", t, 4 * far, struct.unpack_from("<I", t, 4 * c0)[0])
struct.pack_into("<I", t, 4 * c0, far)
f.seek(fat); f.write(t)
PY
if python3 -I "$T" check "$W/c.img" | grep -q "fragmented: /"; then
    python3 -I "$T" check "$W/c.img" > /dev/null && { echo "FAIL control: exit 0 on a fragmented file"; fail=1; } \
        || echo "PASS control: the fragmented file is reported, exit 1"
else
    echo "FAIL control: the fragmented file is not reported"; fail=1
fi
[ $fail = 0 ] && echo "ALL PASS" || echo "FAILED"
exit $fail
