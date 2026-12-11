#!/bin/bash
# run.sh -- the HDMI audio DC blocker.  Usage: sim/audio/run.sh [pass|control|control_glitch|control_hold]
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
W="${ZXN_SIM_DIR:-$ROOT/sim/out}/ghdl_audio"; mkdir -p "$W"
O="--std=08 --workdir=$W"
ghdl -a $O "$ROOT/k325t/rtl/zxn_dcblock.vhd" "$ROOT/sim/audio/tb_dcblock.vhd" && ghdl -e $O tb_dcblock || exit 2
BP=false; NM=false; NH=false; [ "${1:-pass}" = control ] && BP=true; [ "${1:-pass}" = control_glitch ] && NM=true; [ "${1:-pass}" = control_hold ] && NH=true
ghdl -r $O tb_dcblock -gBYPASS=$BP -gNOMEDIAN=$NM -gNOHOLD=$NH 2>&1 | sed 's/.*(report note): //'
exit ${PIPESTATUS[0]}
