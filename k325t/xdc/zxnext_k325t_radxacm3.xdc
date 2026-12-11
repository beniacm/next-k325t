## zxnext_k325t_radxacm3.xdc -- the Next-compatible core on the QMTech XC7K325T CM4 carrier with a Radxa CM3.
## Pins and configuration settings as x16-k325t's k325t_x16_radxacm3.xdc (from the MEGA65 K325T port,
## https://github.com/beniacm/mega65-core-k325t-cm4 2d8929ec7).  Every pin not listed is an input with a
## weak pull-up; this core drives no line of the CM4 bus except rk_miso (D14).

set_property CFGBVS                         VCCO    [current_design]
set_property CONFIG_VOLTAGE                 3.3     [current_design]
set_property BITSTREAM.CONFIG.UNUSEDPIN     PULLUP  [current_design]
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH  4       [current_design]
set_property CONFIG_MODE                    SPIx4   [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE    50      [current_design]
set_property BITSTREAM.GENERAL.COMPRESS     TRUE    [current_design]
set_property BITSTREAM.CONFIG.CONFIGFALLBACK ENABLE [current_design]

## 50 MHz oscillator, SW3, LEDs
set_property -dict {PACKAGE_PIN F22 IOSTANDARD LVCMOS33} [get_ports clk_in]
create_clock -period 20.000 -name clk_in [get_ports clk_in]
## SW3: internal pull-up as well (2026-12-09), the RTL debounces it (2.3 ms) before it can reset the machine
set_property -dict {PACKAGE_PIN U26 IOSTANDARD LVCMOS33 PULLUP TRUE} [get_ports reset_button]
set_property -dict {PACKAGE_PIN R26 IOSTANDARD LVCMOS33} [get_ports {led[0]}]
set_property -dict {PACKAGE_PIN P26 IOSTANDARD LVCMOS33} [get_ports {led[1]}]
set_property -dict {PACKAGE_PIN N26 IOSTANDARD LVCMOS33} [get_ports {led[2]}]

## J11: Sipeed DVI Pmod (green and clock pairs swapped on the board: inverted in RTL, hdmi_out_k325t)
set_property -dict {PACKAGE_PIN C16 IOSTANDARD TMDS_33} [get_ports {tmds_data_p[2]}]
set_property -dict {PACKAGE_PIN B16 IOSTANDARD TMDS_33} [get_ports {tmds_data_n[2]}]
set_property -dict {PACKAGE_PIN B17 IOSTANDARD TMDS_33} [get_ports {tmds_data_p[1]}]
set_property -dict {PACKAGE_PIN A17 IOSTANDARD TMDS_33} [get_ports {tmds_data_n[1]}]
set_property -dict {PACKAGE_PIN A18 IOSTANDARD TMDS_33} [get_ports {tmds_data_p[0]}]
set_property -dict {PACKAGE_PIN A19 IOSTANDARD TMDS_33} [get_ports {tmds_data_n[0]}]
set_property -dict {PACKAGE_PIN B20 IOSTANDARD TMDS_33} [get_ports tmds_clk_p]
set_property -dict {PACKAGE_PIN A20 IOSTANDARD TMDS_33} [get_ports tmds_clk_n]

## Radxa CM3 service bridge, spi3-m0 (/dev/spidev3.0): CLK BCM11 D13, MOSI BCM10 C13, MISO BCM9 D14, CS BCM8 A12
set_property -dict {PACKAGE_PIN D13 IOSTANDARD LVCMOS33 PULLDOWN TRUE} [get_ports rk_sck]
set_property -dict {PACKAGE_PIN C13 IOSTANDARD LVCMOS33 PULLDOWN TRUE} [get_ports rk_mosi]
set_property -dict {PACKAGE_PIN A12 IOSTANDARD LVCMOS33 PULLUP TRUE}   [get_ports rk_cs_n]
set_property -dict {PACKAGE_PIN D14 IOSTANDARD LVCMOS33 DRIVE 8 SLEW FAST} [get_ports rk_miso]
set_property IOB TRUE [get_ports {rk_sck rk_mosi rk_cs_n rk_miso}]

## The cpu clock: the contended 3.5 MHz clock is a register (official top); BUFGMUX_1 cascade as the
## official issue 5 constraints.  The official build gives the 3.5 MHz clock no definition, so in 3.5 MHz
## mode no path into the cpu flip-flops is timed, and the register's fabric route makes that clock late
## against CLK_28 / 14 / 7 (hold races that depend on placement: NOTES.md "Boot reliability").  Here it
## is a generated clock (c3m5), timed in every build.  The register runs on CLK_7A, CLK_7 advanced by
## 1.607 ns in the MMCM (top generic CPU3M5_ADV), and sits next to the first BUFGMUX (measured on the
## routed design before the fix, slow corner: CLK_7 -> BUFGMUX1_i0 output 0.275 ns on the dedicated route; the
## register at SLICE_X81Y196 -> 2.316 ns), so the remaining difference is a few hundred ps the router
## can fix.  (Defined WITHOUT the advance, build 2 of 2026-12-05: the router padded thousands of paths
## for the full fabric delay, WHS -3.5 ns, and failed setup, WNS -8.2 ns.)
## (the c3m5 definition is in zxnext_k325t_radxacm3_impl.xdc, read after synthesis: synthesis times
## ideal clocks, where the advanced edge looks 1.786 ns early on every path into the cpu; with it,
## synthesis's timing optimisation ran for more than 10 minutes instead of 70 s)
set_property LOC SLICE_X81Y196 [get_cells -hier -filter {NAME =~ *CLK_3M5_CONT_reg}]
set_property BEL AFF [get_cells -hier -filter {NAME =~ *CLK_3M5_CONT_reg}]
set_property LOC BUFGCTRL_X0Y2 [get_cells BUFGMUX1_i0]
set_property LOC BUFGCTRL_X0Y4 [get_cells BUFGMUX1_i1]
set_property LOC BUFGCTRL_X0Y9 [get_cells BUFGMUX1_i2]
set_property CLOCK_DEDICATED_ROUTE FALSE [get_nets CLK_3M5_CONT]
set_property CLOCK_DEDICATED_ROUTE ANY_CMT_COLUMN [get_nets CLK_i0]
set_property CLOCK_DEDICATED_ROUTE ANY_CMT_COLUMN [get_nets CLK_i1]

## Clock groups.  System: CLK_28 / 28_n / 14 / 7 / 140 and the cpu clock variants come from one MMCM and
## are timed against each other (the SD emulator's MISO register (140 MHz) feeds the core's SPI master
## (cpu clock) directly, as the official top's MISO pin).  HDMI: frame-locked to CLK_28 through the PLL
## cascade with ratios that are not usable for timing; the official hdmi_frame crosses with its own
## synchronisers (its async reset = clk_hdmi_valid), the audio samples cross unsynchronised as in the
## official top.  Bridge: rk_bridge's own synchronisers, dual-clock RAMs and toggles; the STATUS bytes
## are display values.  DRP: CLK_50 runs the HDMI PLL reprogramming (inputs synchronised there).
## (clock names as Vivado derives them: c*_u = mmcm_sys outputs, clk1 / clk2 / clkhdmi / clkhdmi5 = the
## HDMI PLL cascade inside hdmi_plle2's Xilinx top files, cbr_u = mmcm_br)
set_clock_groups -asynchronous \
    -group [get_clocks {c28_u c28n_u c14_u c7_u c7a_u c140_u}] \
    -group [get_clocks -include_generated_clocks clk1] \
    -group [get_clocks cbr_u] \
    -group [get_clocks {clk_in clk_fb clk_fb2}]

## Asynchronous inputs (synchronised in RTL) and slow outputs
set_false_path -from [get_ports {reset_button rk_sck rk_cs_n rk_mosi}]
set_false_path -to   [get_ports rk_miso]
set_false_path -to   [get_ports {led[*]}]
