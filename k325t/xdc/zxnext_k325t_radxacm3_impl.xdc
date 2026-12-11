## zxnext_k325t_radxacm3_impl.xdc: implementation-only constraints of the Next-compatible core on the
## K325T (read by build.tcl after synth_design; see the cpu clock notes in zxnext_k325t_radxacm3.xdc).
## The contended 3.5 MHz cpu clock as a generated clock: timed in every build, with propagated clocks.
create_generated_clock -name c3m5 -source [get_pins -of [get_cells -hier -filter {NAME =~ *CLK_3M5_CONT_reg}] -filter {REF_PIN_NAME == C}] -divide_by 2 [get_pins -of [get_cells -hier -filter {NAME =~ *CLK_3M5_CONT_reg}] -filter {REF_PIN_NAME == Q}]
## c3m5's ideal edges sit 1.607 ns before the rising edges of c28 / c14 / c7 / c140 (the advance); the
## real edge comes after them (the fabric route and the cascade), as without the advance.  So the
## capture edge for data launched by c3m5 into a rising-edge flip-flop of those clocks is the NEXT one,
## not the one 1.607 ns later (that relation is not real: it made an earlier attempt unbuildable).  The hold
## check then falls on the edge 1.607 ns after the launch, the same real edge, as wanted: no -hold
## multicycle (an earlier attempt had "-hold 1", which moved the check one period earlier and so switched it off).
## Falling-edge captures and the other direction need nothing.
set_multicycle_path 2 -setup -end -from [get_clocks c3m5] -rise_to [get_clocks {c28_u c14_u c7_u c140_u}]
## c3m5 belongs to the system clocks (timed against them) and is asynchronous to the others
set_clock_groups -asynchronous \
    -group [get_clocks c3m5] \
    -group [get_clocks -include_generated_clocks clk1] \
    -group [get_clocks cbr_u] \
    -group [get_clocks {clk_in clk_fb clk_fb2}]
