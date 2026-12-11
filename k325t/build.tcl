# build.tcl -- non-project Vivado build of the Next-compatible core for the K325T.
#   argv: <repo root> <out prefix> <upstream checkout>
# <upstream checkout>: a clone of https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA at dc8d764
# (branch 30204): the HDMI clock generator's Xilinx DRP sources (XAPP888, Xilinx licence) are read from
# there and are not part of this repository.
set root  [lindex $argv 0]
set out   [lindex $argv 1]
set up    [lindex $argv 2]
set_param general.maxThreads [expr {[info exists ::env(VIVADO_THREADS)] ? $::env(VIVADO_THREADS) : 4}]
set part xc7k325tffg676-1
set z $root/third_party/zxnext/src

# the official core (unchanged), without its board tops / VGA / unused files
foreach f [lsort [glob $z/*/*.vhd $z/*/*/*.vhd $z/*/*/*/*.vhd]] {
    if {[string match *zxnext_top_issue* $f]} continue
    if {[string match */hdmi_out_xilinx_a7.vhd $f]} continue
    if {[string match */flashboot_256.vhd $f]} continue
    if {[string match */vga/* $f]} continue
    read_vhdl $f
}
read_vhdl $z/zxnext.vhd
read_verilog [list $z/video/hdmi/hdmidataencoder.v]
# HDMI clock generator: official wrapper (GPL) + Xilinx DRP sources from the upstream checkout
set ck $up/cores/zxnext/src/pll/A7-Issue-5/clk_hdmi
read_verilog [list $ck/drp_plle2.v $ck/drp_mmcme2.v $ck/top_1_plle2.v $ck/top_2_mmcme2.v $ck/top_3_plle2.v]
# board
read_vhdl [list $root/third_party/mega65-k325t/rk_bridge.vhdl $root/third_party/mega65-k325t/sd_emu.vhdl \
    $root/third_party/mega65-k325t/rk_iprog.vhdl]
read_vhdl [list $root/k325t/rtl/zxn_ip_mem.vhd $root/k325t/rtl/zxn_ram.vhd $root/k325t/rtl/zxn_ps2_dev.vhd \
    $root/k325t/rtl/zxn_system.vhd $root/k325t/rtl/zxn_dcblock.vhd $root/k325t/rtl/hdmi_out_k325t.vhd $root/k325t/rtl/rk_bridge_zxn.vhdl \
    $root/k325t/rtl/zxnext_k325t_top.vhd]
read_verilog [list $root/k325t/rtl/zxn_mailbox.v]
read_xdc $root/k325t/xdc/zxnext_k325t_radxacm3.xdc

set gen {}
if {[info exists ::env(ZXN_GENERICS)]} { set gen $::env(ZXN_GENERICS) }
# ZXN_MACHINE_ID: the machine id the core reports in nextreg 0x00 (0..255, default 0x1A).  Synthesis
# always uses the upstream 0x0A; the id is applied to the netlist after opt_design (k325t/machine_id.tcl
# says why)
set mid 0x1A
if {[info exists ::env(ZXN_MACHINE_ID)] && $::env(ZXN_MACHINE_ID) ne ""} {
    if {[catch {scan $::env(ZXN_MACHINE_ID) %i mid} nmid] || $nmid != 1 || $mid < 0 || $mid > 255} {
        error "ZXN_MACHINE_ID '$::env(ZXN_MACHINE_ID)' is not a number 0..255"
    }
}
lappend gen -generic g_machine_id=8'b00001010
synth_design -top zxnext_k325t_top -part $part -include_dirs [list $ck] {*}$gen
report_utilization -file ${out}_util_synth.rpt
# implementation-only constraints (the contended cpu clock, see the xdc)
read_xdc $root/k325t/xdc/zxnext_k325t_radxacm3_impl.xdc
# ZXN_PBLOCK=<clock region range>: keep the machine (instance sys) inside it (a smaller compressed
# bitstream: fewer configuration frames carry logic or routing)
if {[info exists ::env(ZXN_PBLOCK)]} {
    create_pblock pb_sys
    resize_pblock pb_sys -add $::env(ZXN_PBLOCK)
    add_cells_to_pblock pb_sys [get_cells sys]
}
# The nine former BT.656 picture pins of the module (CM4 bus) must be inputs or unused in every Radxa
# bitstream (the module drives them with its own HDMI): no port of this design may sit on one
set bt656 {C12 A13 B15 B9 A8 A9 B14 A14 E18}
foreach p [get_ports] {
    set pin [get_property PACKAGE_PIN $p]
    if {[lsearch -exact $bt656 $pin] >= 0 && [get_property DIRECTION $p] ne "IN"} {
        error "port $p on former BT.656 pin $pin is not an input"
    }
}
# Margin targets (2026-12-09): setup >= +0.2 ns, hold >= +0.03 ns.  Placement and routing run with
# extra clock uncertainty on every clock pair (setup ZXN_SETUP_MARGIN, hold ZXN_HOLD_MARGIN), which is
# removed again before the reports: the reported slack is the real one, the margin is what the tools
# were made to keep.
set su [expr {[info exists ::env(ZXN_SETUP_MARGIN)] ? $::env(ZXN_SETUP_MARGIN) : 0.25}]
set hu [expr {[info exists ::env(ZXN_HOLD_MARGIN)] ? $::env(ZXN_HOLD_MARGIN) : 0.05}]
set_clock_uncertainty -setup $su -from [all_clocks] -to [all_clocks]
set_clock_uncertainty -hold  $hu -from [all_clocks] -to [all_clocks]
# ZXN_CPUCLK_BAD=1: the deliberately bad control of the contended clock -- its register LOC'd far from
# the BUFGMUX (SLICE_X0Y0: about 8.4 ns from CLK_7 to the first BUFGMUX output instead of 2.3) and no
# hold fix into c3m5 during placement and routing (the exception is removed before the reports)
set cpubad [expr {[info exists ::env(ZXN_CPUCLK_BAD)] && $::env(ZXN_CPUCLK_BAD)}]
if {$cpubad} {
    set_property LOC SLICE_X0Y0 [get_cells -hier -filter {NAME =~ *CLK_3M5_CONT_reg}]
    set_false_path -hold -to [get_clocks c3m5]
}
# ZXN_PLACE_DIRECTIVE: a placer directive (a second placement of the same design)
set pd {}
if {[info exists ::env(ZXN_PLACE_DIRECTIVE)]} { set pd [list -directive $::env(ZXN_PLACE_DIRECTIVE)] }
opt_design
source $root/k325t/machine_id.tcl
zxn_set_machine_id $mid
place_design {*}$pd
if {[info exists ::env(ZXN_STOP_AFTER_PLACE)]} {
    report_timing_summary -max_paths 20 -file ${out}_timing_placed.rpt
    report_timing -delay_type min -max_paths 30 -sort_by slack -file ${out}_hold_placed.rpt
    report_timing -delay_type max -max_paths 30 -sort_by slack -file ${out}_setup_placed.rpt
    write_checkpoint -force ${out}_placed.dcp
    return
}
phys_opt_design
route_design
# the cpu clock (BUFGMUX_1 cascade) arrives about 2.4 ns after CLK_28: a few CLK_28 -> cpu clock hold
# paths may be left short by the router (build 5: WHS -0.066 ns, 6 endpoints)
if {[get_property SLACK [get_timing_paths -delay_type min -max_paths 1]] < 0} {
    phys_opt_design -directive ExploreWithHoldFix
    route_design
}
# a second hold-fix pass if the margin is still not kept (the real slack is reported below)
if {[get_property SLACK [get_timing_paths -delay_type min -max_paths 1]] < 0} {
    phys_opt_design -directive ExploreWithHoldFix
    route_design
}
report_timing_summary -max_paths 10 -file ${out}_timing_margin.rpt
set_clock_uncertainty -setup 0 -from [all_clocks] -to [all_clocks]
set_clock_uncertainty -hold  0 -from [all_clocks] -to [all_clocks]
# (Vivado has no reset_path: a -reset_path hold multicycle of 0, the default, cancels the false path)
if {$cpubad} { set_multicycle_path 0 -hold -end -reset_path -to [get_clocks c3m5] }
# the contended clock: hold and setup into / out of c3m5, and its insertion against CLK_7
report_timing -delay_type min -to [get_clocks c3m5] -max_paths 20 -nworst 1 -file ${out}_c3m5_hold.rpt
report_timing -delay_type max -to [get_clocks c3m5] -max_paths 10 -nworst 1 -file ${out}_c3m5_setup.rpt
report_timing -delay_type min -from [get_clocks c3m5] -max_paths 10 -nworst 1 -file ${out}_c3m5_from_hold.rpt
write_checkpoint -force ${out}_routed.dcp
report_utilization -file ${out}_util.rpt
report_utilization -hierarchical -hierarchical_depth 3 -file ${out}_util_hier.rpt
report_timing_summary -max_paths 10 -report_unconstrained -file ${out}_timing.rpt
report_clock_interaction -file ${out}_clock_interaction.rpt
report_clocks -file ${out}_clocks.rpt
report_drc -file ${out}_drc.rpt
report_methodology -file ${out}_methodology.rpt
write_bitstream -force ${out}.bit
