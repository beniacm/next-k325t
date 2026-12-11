#!/bin/bash
# run.sh -- Verilator boot smoke test.  Usage: sim/boot_vl/run.sh [pass|control|full] [ms]
#   The card: ZXN_CARD_IMG = a card image built by tools/zxn_card.py (read in place, writes kept in
#   memory), or ZXN_TBBLUE_FW = a TBBLUE.FW for a generated 64 MB card (+ ZXN_CARD_EXTRA: directories
#   copied onto it as well; 512 MB card).  Firmware and distribution files are not included.
#   ZXN_SIM_DIR (work directory), ZXN_OUT (output directory for this run's frames and file list,
#   default $ZXN_SIM_DIR), ZXN_FRAME_EVERY_MS (a frame every N ms into $ZXN_OUT/frames), ZXN_KEYS.
#   Exit 0 = BOOT SIM PASS.
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SIMDIR="${ZXN_SIM_DIR:-$ROOT/sim/out}"
OUT="${ZXN_OUT:-$SIMDIR}"; mkdir -p "$OUT"
MODE="${1:-pass}"
if [ -n "${ZXN_CARD_IMG:-}" ]; then
    CARDARG="$ZXN_CARD_IMG"
    python3 -I "$ROOT/tools/zxn_card.py" files "$ZXN_CARD_IMG" > "$OUT/card.files" || exit 2
    FWLBA=$(awk '$1=="/TBBLUE.FW"{split($2,a,"-"); print a[1]}' "$OUT/card.files")
else
    FW="${ZXN_TBBLUE_FW:-}"
    [ -f "$FW" ] || { echo "set ZXN_CARD_IMG (a card image) or ZXN_TBBLUE_FW (a TBBLUE.FW)"; exit 2; }
    CARD="$SIMDIR/card${ZXN_CARD_EXTRA:+_full}"
    GEOM=""; [ -n "${ZXN_CARD_EXTRA:-}" ] && GEOM="--size-mb 512 --spc 8"    # 4 KB clusters: shorter FAT scans
    python3 -I "$ROOT/sim/boot/mkcard.py" $GEOM "$CARD" "$FW" ${ZXN_CARD_EXTRA:-} || exit 2
    CARDARG="$CARD/card.sectors"
    FWLBA=$(awk '$1=="TBBLUE.FW"{print $2}' "$CARD/card.expect")
    cp "$CARD/card.files" "$OUT/card.files"
fi
[ -n "$FWLBA" ] || { echo "no TBBLUE.FW in the card's root"; exit 2; }
WH=""; [ "$MODE" = control ] && WH=withhold; [ "$MODE" = full ] && WH=full
if [ -n "${ZXN_FRAME_EVERY_MS:-}" ]; then mkdir -p "$OUT/frames"; export ZXN_FRAMES_DIR="$OUT/frames"; fi
echo "run: $(date '+%F %T') mode $MODE card $CARDARG TBBLUE.FW at $FWLBA"
ZXN_FRAME="$OUT/frame_$MODE.ppm" nice -n 19 "$SIMDIR/vl/obj/Vzxn_system" "$CARDARG" "$FWLBA" "${2:-3000}" $WH
rc=$?
for p in "$OUT"/frame_"$MODE".ppm "$OUT"/frames/*.ppm; do
    [ -f "$p" ] && python3 -I "$ROOT/sim/boot_vl/ppm2png.py" "$p" "${p%.ppm}.png" && rm -f "$p"
done
echo "run: end $(date '+%F %T') rc=$rc"
exit $rc
