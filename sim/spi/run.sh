#!/bin/bash
# run.sh -- SPI master <-> SD emulator bench.  Usage: sim/spi/run.sh [pass|control|control_cs|control_mr|control_reg]
set -u
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
W="${ZXN_SIM_DIR:-$ROOT/sim/out}/ghdl_spi"
mkdir -p "$W"
O="--std=08 -fsynopsys -fexplicit -frelaxed --workdir=$W"
ghdl -a $O "$ROOT/third_party/zxnext/src/serial/spi_master.vhd" "$ROOT/third_party/mega65-k325t/sd_emu.vhdl" \
    "$ROOT/sim/spi/tb_spi_sd.vhd" || exit 2
ghdl -e $O tb_spi_sd || exit 2
MF=true; CG=true; MR=true; RG=true
[ "${1:-pass}" = control ] && MF=false          # the emulator's original MISO timing
[ "${1:-pass}" = control_cs ] && CG=false       # the emulator listening while deselected
[ "${1:-pass}" = control_mr ] && MR=false       # no CMD18
[ "${1:-pass}" = control_reg ] && RG=false      # no CMD9 / CMD10
ghdl -r $O tb_spi_sd -gMISO_ON_FALL=$MF -gCS_GATE=$CG -gMULTI_READ=$MR -gREGISTERS=$RG 2>&1 | sed 's/.*(report note): //'
exit ${PIPESTATUS[0]}
