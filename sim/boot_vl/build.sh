#!/bin/bash
# build.sh -- zxn_system -> Verilog (ghdl --synth, with the sim/lib copies) -> Verilator model with
# main.cpp.  Output: $ZXN_SIM_DIR/vl/obj/Vzxn_system.  Then sim/boot_vl/run.sh.
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
SIMDIR="${ZXN_SIM_DIR:-$ROOT/sim/out}"
W="$SIMDIR/ghdl_synth"; V="$SIMDIR/vl"
rm -rf "$W"; mkdir -p "$W" "$V"
O="--std=08 -fsynopsys -fexplicit -frelaxed --workdir=$W"
SRC=$(find "$ROOT/third_party/zxnext/src" -name '*.vhd' ! -name 'zxnext_top_issue5.vhd' ! -name 'hdmi_plle2.vhd' \
      ! -name 'flashboot_256.vhd' ! -name 'hdmi_out_xilinx_a7.vhd' ! -name 'dpram2.vhd' ! -name 'hdmi_frame.vhd' \
      ! -name 'fifop.vhd' ! -name 't80n_pack.vhd' | sort)
ghdl -i $O $SRC "$ROOT"/sim/lib/{dpram2_sim,fifop_sim,t80n_pack_sim}.vhd "$ROOT/third_party/mega65-k325t/sd_emu.vhdl" \
    "$ROOT"/k325t/rtl/{zxn_ip_mem,zxn_ram,zxn_ps2_dev,zxn_system}.vhd
ghdl -m $O zxn_system > /dev/null
ghdl --synth $O --out=verilog zxn_system > "$V/zxn_system_raw.v" 2> "$V/synth.log"
python3 -I "$ROOT/sim/boot_vl/fixnames.py" "$V/zxn_system_raw.v" "$V/zxn_system.v"
cd "$V"
nice -n 19 verilator --cc --exe --build -j 4 -O3 --x-assign fast --x-initial fast --noassert \
    --default-language 1364-2005 -Wno-fatal -Wno-lint -Wno-style --top-module zxn_system --Mdir obj zxn_system.v "$ROOT/sim/boot_vl/main.cpp" \
    -CFLAGS "-O2" > verilator.log 2>&1 || { tail -30 verilator.log; exit 1; }
ls -l obj/Vzxn_system
