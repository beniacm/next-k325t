# machine_id.tcl -- the machine id (nextreg 0x00) of the Next-compatible core, applied to the netlist.
#
# Synthesis always runs with the upstream id 0x0A (generic g_machine_id).  A different id changes the
# whole synthesized netlist, not only the constant: the nextreg read multiplexer is merged into the cpu's
# logic, and a 0x1A synthesis differed from the 0x0A one in about 1,900 cells, most of them in the cpu.
# Builds of that netlist met timing and booted 1 of 15 times; the 0x0A netlist booted 20 of 20 (NOTES.md,
# "Machine id").  zxn_set_machine_id therefore keeps the 0x0A netlist and changes only what a cpu read of
# nextreg 0x00 returns: for every bit that differs from 0x0A, a LUT in front of the read register
# port_253b_dat forces the bit in the cycle the register is loaded for a cpu read of register 0x00
# (port 0x253B read starting, nr_register = 0x00).  That is the only way software reads the id
# (zxnext.vhd: port_253b_dat <= g_machine_id; the Pi debug path is not built).
# Called after opt_design, before place_design.

proc zxn_set_machine_id {id} {
    set base 0x0A
    set diff [expr {($id ^ $base) & 0xFF}]
    if {$diff == 0} { puts "machine id [format 0x%02X $id]: the synthesized value, no change"; return }
    set z sys/zxnext
    proc q_net {c} { return [get_nets -of [get_pins $c/Q]] }
    set nr {}
    for {set k 0} {$k < 8} {incr k} { lappend nr [q_net $z/nr_register_reg[$k]] }
    set qq0 [q_net $z/port_253b_rd_qq_reg[0]]
    set rd  [get_nets -of [get_pins $z/port_253b_rd_qq_reg[0]/D]]
    # sel = (nr_register = 0x00) and port_253b_rd = 1 and port_253b_rd_qq(0) = 0
    create_cell -reference LUT6 $z/zxn_id_z
    set_property INIT 64'h0000000000000001 [get_cells $z/zxn_id_z]
    create_cell -reference LUT5 $z/zxn_id_sel
    set_property INIT 32'h00020000 [get_cells $z/zxn_id_sel]
    create_net $z/zxn_id_z_n
    create_net $z/zxn_id_sel_n
    for {set k 0} {$k < 6} {incr k} { connect_net -hier -net [lindex $nr $k] -objects [get_pins $z/zxn_id_z/I$k] }
    connect_net -hier -net $z/zxn_id_z_n -objects [list [get_pins $z/zxn_id_z/O] [get_pins $z/zxn_id_sel/I0]]
    connect_net -hier -net [lindex $nr 6] -objects [get_pins $z/zxn_id_sel/I1]
    connect_net -hier -net [lindex $nr 7] -objects [get_pins $z/zxn_id_sel/I2]
    connect_net -hier -net $qq0 -objects [get_pins $z/zxn_id_sel/I3]
    connect_net -hier -net $rd  -objects [get_pins $z/zxn_id_sel/I4]
    connect_net -hier -net $z/zxn_id_sel_n -objects [get_pins $z/zxn_id_sel/O]
    for {set k 0} {$k < 8} {incr k} {
        if {!(($diff >> $k) & 1)} continue
        set t [expr {($id >> $k) & 1}]
        set dpin [get_pins $z/port_253b_dat_reg[$k]/D]
        set oldd [get_nets -of $dpin]
        # I0 = sel, I1 = the old D: t = 1 -> sel or D (4'hE), t = 0 -> not sel and D (4'h4)
        create_cell -reference LUT2 $z/zxn_id_d$k
        set_property INIT [expr {$t ? "4'hE" : "4'h4"}] [get_cells $z/zxn_id_d$k]
        create_net $z/zxn_id_d${k}_n
        disconnect_net -net $oldd -objects $dpin
        connect_net -hier -net $z/zxn_id_sel_n -objects [get_pins $z/zxn_id_d$k/I0]
        connect_net -hier -net $oldd -objects [get_pins $z/zxn_id_d$k/I1]
        connect_net -hier -net $z/zxn_id_d${k}_n -objects [list [get_pins $z/zxn_id_d$k/O] $dpin]
    }
    puts "machine id [format 0x%02X $id]: bits [format 0x%02X $diff] of nextreg 0x00 forced on cpu reads"
}
