#!/bin/bash
# run.sh -- boot smoke test (tb_boot.vhd) with GHDL.  Usage: sim/boot/run.sh [pass|control] [ms]
#   ZXN_TBBLUE_FW  the distribution's TBBLUE.FW (not included; required)
#   ZXN_SIM_DIR    work directory (default sim/out in the repository, ignored by git)
# Exit status 0 = the bench printed BOOT SIM PASS.
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
MODE="${1:-pass}"
TL="${2:-1500}"
FW="${ZXN_TBBLUE_FW:-}"
SIMDIR="${ZXN_SIM_DIR:-$ROOT/sim/out}"
W="$SIMDIR/ghdl"
mkdir -p "$W"
[ -f "$FW" ] || { echo "TBBLUE.FW not found: $FW (set ZXN_TBBLUE_FW)"; exit 2; }
python3 -I "$ROOT/sim/boot/mkcard.py" "$SIMDIR/card" "$FW" || exit 2
FWLBA=$(awk '$1=="TBBLUE.FW"{print $2}' "$SIMDIR/card/card.expect")
O="--std=08 -fsynopsys -fexplicit -frelaxed --workdir=$W"
SRC=$(find "$ROOT/third_party/zxnext/src" -name '*.vhd' ! -name 'zxnext_top_issue5.vhd' ! -name 'hdmi_plle2.vhd' \
      ! -name 'flashboot_256.vhd' ! -name 'hdmi_out_xilinx_a7.vhd' ! -name 'dpram2.vhd' ! -name 'hdmi_frame.vhd' ! -name 'fifop.vhd' | sort)
ghdl -i $O $SRC "$ROOT/sim/lib/dpram2_sim.vhd" "$ROOT/sim/lib/fifop_sim.vhd" "$ROOT/third_party/mega65-k325t/sd_emu.vhdl" \
    "$ROOT/k325t/rtl/zxn_ip_mem.vhd" "$ROOT/k325t/rtl/zxn_ram.vhd" "$ROOT/k325t/rtl/zxn_ps2_dev.vhd" \
    "$ROOT/k325t/rtl/zxn_system.vhd" "$ROOT/sim/boot/tb_boot.vhd" || exit 2
ghdl -m $O tb_boot 2>&1 | grep -v -e "warning" -e "^\s" -e "^analyze" -e "^elaborate" | grep . && exit 2
WH=false; [ "$MODE" = control ] && WH=true
echo "run: mode $MODE, TBBLUE.FW at sector $FWLBA, limit $TL ms, $(date '+%F %T')"
cd "$SIMDIR"
nice -n 19 ghdl -r $O tb_boot -gCARD="$SIMDIR/card/card.sectors" -gFW_LBA="$FWLBA" -gWITHHOLD=$WH \
    -gTLIMIT_MS="$TL" -gSCREEN_FILE="$SIMDIR/screen_$MODE.hex" --ieee-asserts=disable 2>&1 | grep -v "^\s*$"
rc=${PIPESTATUS[0]}
[ -f "$SIMDIR/screen_$MODE.hex" ] && python3 -I "$ROOT/sim/boot/screen.py" "$SIMDIR/screen_$MODE.hex" "$SIMDIR/screen_$MODE.png"
echo "run: end $(date '+%F %T') rc=$rc"
exit $rc
