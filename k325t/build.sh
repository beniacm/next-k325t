#!/bin/bash
# build.sh -- bitstream of the Next-compatible core for the K325T.  Usage: k325t/build.sh [name]
#   ZXNEXT_UPSTREAM  (required) clone of https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA checked out at
#                    dc8d764 (branch 30204); only its Xilinx HDMI-clock DRP sources are used
#   ZXN_GENERICS     extra synth_design options, e.g. "-generic HARD_RESET_IPROG=1"
#   ZXN_MACHINE_ID   machine id in nextreg 0x00 (default 0x1A; applied after synthesis, k325t/machine_id.tcl)
#   VIVADO, VIVADO_THREADS (4), BITDIR (build/bit), MAX_LOAD (13), MAX_VIVADO (6)
# Waits while the 1-minute load average is MAX_LOAD or more or MAX_VIVADO or more Vivado processes run,
# builds at nice 19, keeps the .bit and the reports under $BITDIR, deletes its run directory.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NAME="${1:-zxnext_k325t_radxacm3}"
UP="${ZXNEXT_UPSTREAM:?set ZXNEXT_UPSTREAM to the upstream checkout at dc8d764}"
BITDIR=${BITDIR:-$ROOT/build/bit}
RUN="$ROOT/build/run_$NAME"
VIVADO="${VIVADO:-$HOME/Xilinx/2025.2.1/Vivado/bin/vivado}"
MAX_VIVADO="${MAX_VIVADO:-6}"
MAX_LOAD="${MAX_LOAD:-13}"
export VIVADO_THREADS="${VIVADO_THREADS:-4}"
want=dc8d76419a6968d6c93bfa5f62231a40ad8b4221
have=$(git -C "$UP" rev-parse HEAD 2>/dev/null)
[ "$have" = "$want" ] || { echo "ZXNEXT_UPSTREAM ($UP) is at '$have', need $want"; exit 2; }
while true; do
    n=$(ps -eo args | grep -c "[u]nwrapped/lnx64.o/vivado")
    load=$(cut -d' ' -f1 /proc/loadavg)
    if [ "$n" -lt "$MAX_VIVADO" ] && python3 -c "import sys; sys.exit(0 if $load < $MAX_LOAD else 1)"; then
        echo "$(date '+%F %T') $n Vivado processes, load $load: starting"; break
    fi
    echo "$(date '+%F %T') $n Vivado processes, load $load: waiting"; python3 -c "import time; time.sleep(120)"
done
avail=$(df --output=avail -k / | tail -1)
[ "$avail" -lt $((8 * 1024 * 1024)) ] && { echo "less than 8 GB free on /: not building"; exit 1; }
rm -rf "$RUN"; mkdir -p "$RUN/init" "$BITDIR"
# dpram2.vhd opens its default init file "init/none.bin.txt" relative to the run directory
cp "$ROOT/third_party/zxnext/src/ram/init/none.bin.txt" "$RUN/init/"
cd "$RUN"
echo "START $(date '+%F %T') commit $(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null) dirty $(git -C "$ROOT" status --short | wc -l)"
nice -n 19 "$VIVADO" -mode batch -nojournal -log "$RUN/vivado.log" -source "$ROOT/k325t/build.tcl" \
    -tclargs "$ROOT" "$RUN/$NAME" "$UP"
rc=$?
echo "VIVADO_RC=$rc END $(date '+%F %T')"
for f in "$RUN/$NAME".bit "$RUN/$NAME"_*.rpt "$RUN/$NAME"_routed.dcp "$RUN/$NAME"_placed.dcp; do [ -f "$f" ] && cp "$f" "$BITDIR/"; done
cp "$RUN/vivado.log" "$BITDIR/${NAME}_vivado.log" 2>/dev/null
[ -f "$BITDIR/$NAME.bit" ] && ls -l "$BITDIR/$NAME.bit" && md5sum "$BITDIR/$NAME.bit"
cd "$ROOT" && rm -rf "$RUN"
exit $rc
