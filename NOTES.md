# next-k325t: engineering notes

Decisions, measurements and open questions of the Next-compatible core on the QMTech XC7K325T board
with a Radxa CM3 module.  Overview and use: `README.md`; design reference: `doc/k325t_board.md`.

## Naming and licence

The core sources are GPL-3.0-or-later.  The licence of the official system distribution says that
systems built from the sources may not be identified as "ZX Spectrum Next" computers nor use its logo
screen; text and strings we add say "Next-compatible core".  Upstream's files (`third_party/zxnext`)
stay byte for byte as they are.  The firmware, NextZXOS, its ROMs and the distribution are not free
and never enter this repository; card images neither.

## Facts: issue 5 (KS3)

- KS3 = the third Kickstarter (2025).  The core calls its board **issue 5** (`zxnext_top_issue5.vhd`,
  nextreg 0x0F board id 3; issue 4 = KS2 = 2).  Upstream commit messages "KS3 build after pcb changes"
  (0e216e3, 2025-11-04) tie the two names.
- FPGA XC7A35T-2CSG324 (issue 4: XC7A15T-1CSG324), from the Vivado project files.  SRAM
  IS61WV204816BLL-10 (2M x 16 = 4 MB; issue 4: 2 MB).  50 MHz oscillator, 16 MB SPI flash.
- Differences software can see (core 3.02.03 / 3.02.04 sources): nextreg 0x0F reads 3; nextreg 0x04
  (config-mode RAM bank) 8 bits wide = 4 MB reachable in config mode only (the machine itself still
  maps 2 MB); nextreg 0x81 bit 3 drives the +3 FDC signals on the expansion bus; nextreg 0x0A bit 5
  swaps SD0 / SD1 (all boards, with lock bit 2 since 3.02.04); VGA out 24-bit (ADV7125, 12 DDR pins)
  and a VGA test pattern.  Everything else is the same core.
- Core versions upstream (branch list checked 2026-12-09): master = 3.02.03 (b047011, 2025-11-06);
  branch 30204 = **3.02.04** (dc8d764, 2026-05-28, newest numbered release; boot from internal or
  external SD, Pi SPI slave debug interface, settings in flash); branch 30205 = work in progress, not
  used.  (The distribution 26.11a lists core 3.03.03 for issue 5; the upstream repository had no 3.03.x
  branch or tag on 2026-12-09.)
- Licences of the upstream files: `third_party/zxnext/UPSTREAM.md`.  `pll/A7-Issue-5/clk_hdmi/*`,
  `clk_system/*` and `system_mmcme2.v` are Xilinx XAPP888 code ("Copyright Xilinx, confidential and
  proprietary"): **not in this repository**, the `clk_hdmi` files are read at build time from an
  upstream checkout.  The six `.xcix` Xilinx IP memories: not used (replaced).

## Decisions

- Source base: the upstream tree at 3.02.04, not a derivative for other FPGA families.  It targets
  Xilinx 7-series: the same MMCM / PLL / BUFGMUX / ODDR primitives exist on the Kintex-7.
- `third_party/zxnext/` = upstream's files byte for byte.  Board files are ours.  A later core version
  = replace that tree + diff the issue 5 top against `k325t/rtl/zxn_system.vhd` and
  `zxnext_k325t_top.vhd`.
- RAM: block RAM, `RAM_KB` = 1024 (the standard 1 MB machine: 768 KB free).  2 MB would need 512
  RAMB36, the K325T has 445.  The SRAM timing (request at a 28 MHz edge, byte latched at the next) is
  the block RAM's own, so no wait states and no core change.  2 MB = a possible phase 2: the upper 1 MB
  in DDR3 (MIG) needs a wait input into the core (z80_wait_n) and Layer 2 prefetch; not started.
- SD: the card is emulated (`sd_emu`, served by the module over the SPI bridge) on SD0; SD1 empty.  The
  module serves an image file.  No physical SD signals.
- `sd_emu` answers CMD9 / CMD10 (generic REGISTERS) with a constant SDHC CSD v2.0 (32 GB) and CID:
  NextZXOS's card driver reads the CSD at init; without it the boot bench showed "Drive C: not found"
  after the firmware had started NextZXOS.  sim/spi checks the CSD and its CRCs (control_reg).
- `sd_emu` gets generic MISO_ON_FALL: the core's SPI master samples MISO at the falling edge of its pin
  SCK (one cpu clock after the rising edge); the emulator's original timing (next bit right after the
  rising edge) shifted every byte by one bit (R1 read as FE).  sim/spi shows it (pass + control).
- SPI flash: not connected (reads $FF).  The board's flash holds the MEGA65 / X16 bitstreams; the
  core's firmware would write cores and settings to its flash.
- HDMI in every video mode: the upstream top stops its HDMI clocks in VGA 2..6 (its system clock is
  reprogrammed to 29.5..33 MHz there).  Here the clock is 28 MHz in every mode, so HDMI runs in all of
  them: a card whose CONFIG.INI says timing=2..6 still gives a picture.
- STATUS byte 51 = 0x80 (capabilities valid, no Linux picture receiver).  The nine former BT.656 pins
  of the module are unused (pulled up); build.tcl refuses a port on one of them unless it is an input.
- Clocks: one MMCM 50 MHz x 14 = 700 MHz: 28 (/25), 28 inverted, 14, 7, 140 (/5, SD emulator), and
  CLK_7A (below).  Fixed 28 MHz in all video modes (upstream: DRP-reprogrammed for VGA 1-6; HDMI in
  VGA 0 / 1 only).  cpu clock tree as upstream (CLK_3M5_CONT register + 3 BUFGMUX_1).  HDMI: the
  upstream hdmi_plle2 chain (PLL -> MMCM -> PLL from CLK_28, DRP per machine timing) so HDMI frames are
  locked to the machine's: 27.043 (48K 50 Hz), 26.654 (128K 50), 26.367 (Pentagon), 26.660 (48K 60),
  26.192 MHz (128K 60), 864x625 / 858x525.  Fixed chains without DRP need 3 stages for the 50 Hz modes
  (12 CMT blocks); one fixed 27.000 MHz clock cannot be frame-locked.
- Machine id (nextreg 0x00) 0x1A, not the original machine's 0x0A (top generic g_machine_id;
  `ZXN_MACHINE_ID` sets another value at build time); board issue 3 as the upstream issue 5 top. In the
  core the id only matters for 0xFA (anti-brick boot ROM and reset, zxnext.vhd). In the firmware (source
  in the distribution, src/firmware, 1.44; the 1.46 binary has the same table and screen block): the
  boot screen is chosen by the id's high nibble (boot.c `s[]`, `l = 8896*s[mach_id>>4]`), high nibbles
  1-8 = screen 0, the TBBlue screen; the settings editor accepts ids whose low nibble is A (editor.c);
  the extra-cores and updater modules accept only 0x0A (cores.c, updater.c: "Unsupported machine"), so
  they do not touch this board's flash; 0x08 (EMULATORS) is special-cased in the firmware and in
  NextZXOS. Boot bench: with 0x1A the firmware shows the TBBlue screen.
- Hard reset (F1, nextreg 0x02): the original board reloads the core from flash.  Generic
  HARD_RESET_IPROG: false (JTAG loads) = restart the power-on reset (config-mode registers keep their
  values: the boot ROM does not run again); true = IPROG to HARD_RESET_ADDR (a flash slot of this core).
- Keyboard: PS/2 set-2 bytes from the module into a PS/2 device emulator on the core's own PS/2
  decoder (keymaps, F-keys, NMI keys as upstream).  Mouse: packets accumulated as ps2_mouse.v (dpi,
  button swap).  Joysticks: core order bits straight from the module.  g_option X"FFF2" as the
  upstream build (Pi SPI slave present, its pins idle).

## Simulation

- `sim/spi/run.sh [pass|control|control_cs|control_mr|control_reg]`: spi_master + sd_emu at 28 / 14 /
  7 / 3.5 MHz.  pass = R1 01, R7 01 00 00 01 AA at all four speeds, CMD58 after a CMD0 to the other
  card still 00, CMD18 blocks, CSD / CID with their CRCs; control (original emulator timing) = R1 FE:
  FAIL as required; control_cs (CS_GATE false): FAIL as required (found in the boot bench: the
  3.02.04 boot ROM initialises SD0, then probes SD1, and the CMD0 sent to SD1 reset the SD0 emulator).
- `sim/boot/run.sh [pass|control] [ms]`: zxn_system with the 3.02.04 boot ROM; the bench serves a 64 MB
  FAT32 card holding a TBBLUE.FW (from the distribution, not included).  Criteria (tb_boot.vhd
  header): C1 CMD0 seen, C2 sector 0 served, C3 >= 16 further reads, C4 the first sector of TBBLUE.FW
  served.  Control: no read answered, must fail.  GHDL mcode: 3-6 s per simulated ms (too slow: the
  boot ROM's SD1 probe alone waits about 1.6 s).
- `sim/boot_vl/build.sh` + `run.sh [pass|control|full] [ms]`: the same bench on Verilator 5
  (zxn_system -> Verilog by ghdl --synth; `fixnames.py` repairs one duplicate net name in the T80N
  output; `sim/lib/t80n_pack_sim.vhd` drops an unused package signal), about 100 simulated ms per
  second.  pass = BOOT SIM PASS at 1752.5 ms (CMD0/8/ACMD41/58 on SD0 at 54.7 ms, SD1 probe, SD0 again
  at 1697 ms, reads of the MBR, the FAT32 boot sector, the root directory and TBBLUE.FW from 1737 ms);
  control = BOOT SIM FAIL (C1 only).  `full` (not a criterion), with the distribution's directories on
  the card (`ZXN_CARD_EXTRA`): the firmware reads /MACHINES/NEXT/MENU.DEF at 1889 ms, reads TBBLUE.FW's
  data with CMD18 (without MULTI_READ: "Error reading TBBLUE.FW data!"), and at 9 s shows its
  first-boot video mode test ("Mode 7/50Hz/scan*2 - Cycling ALL modes"; no CONFIG.INI on the bench
  card): CPU, RAM, ULA / Layer 2 / palette and the firmware run.  `files_read.py` maps the log to
  files; `ZXN_FRAME` writes the core's last video frame (RGB333 inside the HDMI window) as PPM / PNG.
- `sim/audio/run.sh`: zxn_dcblock (offset removed, tones, a reset pulse) with controls.
- Simulation-only copies: `sim/lib/dpram2_sim.vhd` (VHDL-87 file syntax), `sim/lib/fifop_sim.vhd`
  (to_unsigned(-1) bound error), `sim/lib/t80n_pack_sim.vhd`.

## Build

`k325t/build.sh` (Vivado 2025.2.1, xc7k325tffg676-1, 4 threads, nice 19; `ZXNEXT_UPSTREAM` = a clone
of the upstream repository at dc8d764).  Margin targets setup >= +0.2 ns and hold >= +0.03 ns,
reached by over-constraint: placement and routing run with an extra clock uncertainty on every clock
pair (setup 0.25 ns, hold 0.05 ns; ZXN_SETUP_MARGIN / ZXN_HOLD_MARGIN), removed before the reports
(`*_timing_margin.rpt` = with it, `*_timing.rpt` = the real slack).

The candidate build (2026-12-09/10, the design of this tree; the three builds of the boot count
below):

| build | WNS | WHS | LUTs | registers | `.bit` bytes | time |
|---|---|---|---|---|---|---|
| fix | +0.238 ns | +0.034 ns | 11,138 | 7,838 | 4,606,765 | 2 h 48 min |
| fix, second placement (`ZXN_PLACE_DIRECTIVE=AltSpreadLogic_medium`) | +0.431 ns | +0.101 ns | 11,150 | 7,838 | 4,705,845 | 2 h 18 min |
| bad control (`ZXN_CPUCLK_BAD=1`) | -2.028 ns | -5.269 ns | 11,127 | 7,840 | 4,849,233 | 1 h 43 min |

All: 280 / 445 RAMB36 tiles (256 for the 1 MB RAM), 15 BUFGCTRL, 3 MMCM, 2 PLL, 0 critical warnings.
The three ran overlapping on one PC (4 threads each); a single build of the design before the
clock fix took about 12 minutes.  The fix's configuration data (the `.bit` file's 'e' field, 4,606,620
bytes) has md5 b4a8b76a1a3ad6194aa9b3b2d57560fa; the file's md5 differs per build (the header
carries the build time).  Two builds of one earlier design gave identical configuration data.

Earlier findings: defining the contended clock as a generated clock WITHOUT the advance made the
router pad thousands of CLK_28 -> cpu clock paths (WHS -3.5 ns) and fail setup (WNS -8.2 ns); a few
CLK_28 -> cpu clock hold paths can be left short by the router (2.4 ns BUFGMUX skew) -> post-route
`phys_opt_design -directive ExploreWithHoldFix` when hold fails; a pblock keeping the machine in 8 of
10 clock regions made the bitstream larger, not smaller.

## Board results

2026-12-09 (JTAG load from the module, card = distribution 26.11a plus own files, as an image file
served by the module): firmware 1.46 boot screen ("Core 3.02.04"), NextZXOS 2.10a menu after the
first-boot welcome, keyboard (viewer and m65d), a .nex from the card, BEEP on HDMI audio (-30 dBFS AC;
a DC offset of 6656 from the upstream audio path, removed by zxn_dcblock since), own files in CAT, NMI
menu, soft reset (F4); hard reset only by reloading the core (F1 has no PS/2 entry in the core's
keymap, NMI + digit needs the membrane); drive button off in software (nextreg 6 bit 4 = 0 under
NextZXOS).  HDMI timings captured stable in the matching profile: 128K/+3 50 and 60 Hz, 48K 50 and
60 Hz, Pentagon; the capture dongle locks in all of them.  Geometry: HDMI 720x576 (50 Hz) / 720x480
(60 Hz), one HDMI pixel per 14 MHz sample (hi-res pixels 1:1, lo-res 2:1), every machine line twice;
128K 50 Hz: 256x192 area at x 96..607, y 96..479, 320x256 area at x 32..671, y 32..543; the first 16
(128K) / 32 (48K) HDMI columns are the machine's blanking (black).  `HDMI_TEST=2` +
`tools/capture_check.py` check that a capture is 1:1.

### HDMI audio: DC blocker and the open spike question

- The upstream top sends the unsigned 13-bit mix as signed PCM: a constant offset (rest 1536 = Pi-I2S
  idle 512 + DACs idle 1024, i.e. 6144 at 16 bits).  zxn_dcblock (first-order, 8.5 Hz corner, -0.12 dB
  at 50 Hz, flat from 440 Hz) removes it: silence 0.  A run-time bypass (mailbox DIAG 06 b0) selects
  the upstream path again; STATUS 84 b0 shows it (0 after every load).
- OPEN: the first DC-blocker build (before the clock fix) showed spikes of about -6144 for 1-3 samples
  (the filter's input reading 0 for about 37 us, one machine-reset length), every 2.69 s in one
  session, 0 and 1 event in two later 60 s runs.  Facts: the core RTL shows zeros only during machine
  resets (Verilator, 0-17.9 s); the filter arithmetic is clean (550,000 ticks, four input levels); the
  SPI link is clean at 10-50 MHz (3000 test pairs per rate) and at the idle menu no INPUT / CORE_PUT
  frame is sent; a diagnostic build with the same filter ran 60 s at the menu with 0 spikes and its
  reset counters unchanged.  Probably the untimed contended clock (resets); not yet re-measured on the
  candidate build.  The filter input is held during a machine reset since.
- Reset diagnosis (STATUS 72..83): MMCM lock drops, INPUT ctrl b0, SW3 presses, hard-reset requests,
  machine reset entries, CLK_28 cycles with the mix at 0 outside a reset.  Controls on the board: F4
  moves only "machine resets", the module's `reset` moves ctrl0 and machine resets.
- SW3 (U26) went raw (2 flip-flops, no pull, no debounce) into the reset; now internal pull-up and a
  2.3 ms debounce.

### Boot reliability and the contended 3.5 MHz clock

Shown on the board (JTAG loads interleaved, no key, frames at 25 / 40 s classed against reference
frames): four builds before the fix reached the NextZXOS welcome 5/5, 5/5, 1/5 and 0/5.  Bad loads
hang after about 79 card reads (good: about 134), no read error, no reset loop.  Same daemon, same
card: the failure depends on the build.  The SD path core <-> sd_emu is timed and alike in a good
and a bad build.

Cause: in 3.5 MHz mode the CPU clock comes from the fabric flip-flop CLK_3M5_CONT (on CLK_7) through
the BUFGMUX cascade; that clock has no definition (as in the upstream xdc), so no path into the CPU
flip-flops is timed in that mode, and its edge is late by clk-to-q plus a placement-dependent route.
Defined as a generated clock for analysis only: hold c28 -> c3m5 worst -2.143 ns (a build that
boots) / -2.847 ns (one that fails), >= 1000 negative paths each; c14 -1.771 / -2.425; c7 -1.357 /
-2.431; c140 -> c3m5 (the SD MISO pair) -0.376 / -1.882; the reverse direction clean.

The fix: the CLK_3M5_CONT register on CLK_7A = CLK_7 advanced by 1.607 ns (MMCM CLKOUT1B of CLKOUT1
at 175.95 deg; an output divided by 100 cannot be shifted past 229.95 deg, so CLK_14 moved to
CLKOUT4), LOC'd at SLICE_X81Y196 beside BUFGMUX1_i0 (BUFGCTRL_X0Y2); c3m5 = generated clock (divide by
2 from the register's C pin) in `zxnext_k325t_radxacm3_impl.xdc`, read after synthesis; one setup
multicycle (c3m5 -> rising c28 / c14 / c7 / c140: next edge), no hold multicycle.  Measured before
the fix (slow corner): CLK_7 to the first BUFGMUX output 0.275 ns, the register's path 2.3 (beside
it) .. 8.4 ns (SLICE_X0Y0).  Attempts that did not work: c3m5 defined during synthesis (ideal clocks
make every path into the cpu 1.8 ns tight, synthesis stalled); -4.5 deg on a /100 output (DRC
AVAL-139); a falling-edge register (the tools lost c3m5's source latency and put its edges half a
cycle off, WNS -4.9 ns; its "-hold 1" multicycle switched the hold check off).

Prediction made before the count: fix = 10/10, bad control <= 2/10.  Board count 2026-12-10 (30
JTAG loads interleaved, no keys, 25 / 40 s frames against references): fix 10/10 and second placement
10/10 to the NextZXOS welcome; the bad control (register at SLICE_X0Y0, no hold fix into c3m5) 0/10
(hung after about 79 card reads; 2 loads in a reset loop with 16 machine resets).

Upstream constraints (issue 4/5 xdc): no definition and no placement for the 3.5 MHz clock, only
CLOCK_DEDICATED_ROUTE on CLK_i0 / CLK_i1 and the 50 MHz input over-constrained to 16.9 ns; xc7a35t -2.

Not yet done on the candidate build: 60 minutes at the NextZXOS menu with the status counters read
every 30 s and the audio captured; sound, typing, a program from the card and a soft reset on this
build.

### Machine id 0x1A builds (2026-12-11)

| build | WNS | WHS | LUTs | registers | `.bit` bytes | configuration data md5 | board |
|---|---|---|---|---|---|---|---|
| default (0x1A), release bdcb00b | +0.375 ns | +0.103 ns | 11,064 | 7,826 | 4,555,669 | 61b970cfa8a607221b2eccef0f121936 | 1 of 5 |
| default (0x1A), release e7ef9d8, second placement (`ZXN_PLACE_DIRECTIVE=AltSpreadLogic_medium`) | +0.349 ns | +0.103 ns | 11,090 | 7,826 | 4,605,921 | 67f84cbad1b3a4f2ab2afd43227a2383 | 0 of 10 |
| `ZXN_MACHINE_ID=0x0A`, release 8316f9f | +0.238 ns | +0.034 ns | 11,138 | 7,838 | 4,606,765 | b4a8b76a1a3ad6194aa9b3b2d57560fa (= the fix build) | - |
| fix build + ECO (id 0x1A) | +0.238 ns | +0.034 ns | 11,140 | 7,838 | 4,606,765 | - | 10 of 10 |
| default (0x1A), release af64241 (id applied after synthesis) | +0.550 ns | +0.053 ns | 11,159 | 7,838 | 4,440,813 | d5eb9c72e38bb1c5369752fd8af9394b | 0 of 10 |
| default (0x1A), release 3f0f6f6 (CMD18 fix) | +0.391 ns | +0.101 ns | 11,139 | 7,838 | 4,881,869 | 6931c6ea3dd29daaf4328200735a504e | 10 of 10 |
| default (0x1A), release 3f0f6f6, second placement | +0.257 ns | +0.102 ns | 11,172 | 7,838 | 5,164,121 | efc4c56cbf6d4be6d390fe7fcfaffd4e | 10 of 10 |
| `ZXN_MACHINE_ID=0x0A`, release 3f0f6f6 | +0.280 ns | +0.101 ns | 11,154 | 7,838 | 4,967,709 | c1e1d6030a695b4818d62219d522c195 | 10 of 10 |

- Both builds about 35 minutes each (4 threads).
- Board, default build under the second placement: 0 of 10 loads reached the NextZXOS menu (count criteria
  fixed before the loads: the TBBlue screen within 10 s, no original logo screen, the menu by 25 s and at 40 s).
  Every load showed the TBBlue screen from 3 to 7 s; then 8 loads a black picture, 1 a different black
  picture, 1 alternating grey and black.  The same session's control, the older 0x0A build, reached the menu
  2 of 2.  Timing was met; 0 critical warnings (the 35 TIMING-17 methodology warnings of every build).
- Board, default build: 1 of 5 loads reached the NextZXOS menu.  The others: a reset loop, garbage on
  the screen, a hang on a grey screen, a corrupted firmware screen.  Controls in the same session and
  with the same card: the fix build 5 of 5, an older 0x0A build 2 of 2.  The firmware showed the
  TBBlue screen in every load of the default build.
- Clock check of the failing build's routed design against the relations of "Boot reliability": every
  relation met as in the fix build; the same register and buffer sites; insertion at the first BUFGMUX
  6.412 / 2.832 ns (slow / fast) against 6.411 / 2.831 ns.  The c3m5 model does not tell the two
  builds apart.
- Other untimed logic (check_timing, the same in both builds): fabric clocks in the PS/2 host engine
  (`clk_28_div(6)` = the 218 kHz PS/2 clock, `ps2_iobase` edge-triggered handshakes), the Pi I2S
  enables `nr_a2_pi_i2s_ctl(7..6)`, 78 unconstrained endpoints (PS/2 host engine and Pi I2S slave).
  Defined retroactively, the PS/2 clock shows hold violations into it in both builds (3 endpoints,
  -0.889 / -0.348 ns): it does not tell the two builds apart either.
- ECO: the fix build's routed design with two LUTs added that set bit 4 of nextreg 0x00 on reads
  (0x0A -> 0x1A); every other cell on its site, only the nets touched by the change re-routed.  Board:
  10 of 10 to the NextZXOS menu, the TBBlue screen in each.  So the default build's failures come from
  its placement, not from the machine id.  Cause: "Boot failures: the CMD18 LBA race" below.

### Boot failures: the CMD18 LBA race (2026-12-11)

- Symptom: after the firmware screen the machine hangs (dark picture, video running, no more card
  reads) or resets in a loop.  Per load, not per bitstream: the same bitstream booted 3 of 23 times.
  Failing loads stop after the last file the firmware loads (`/MACHINES/NEXT/enNxtmmc.rom`, read
  with CMD18) and never read `NEXTZXOS/AUTOEXEC.1ST`.  Timing (all exceptions, and re-timed with the
  clock definitions only) and the CDC report did not separate good from bad builds.
- Cause: with MULTI_READ, sd_emu raised `rd_req` and incremented `req_lba` in the same CLK_SD clock
  (M_RD_NEXT).  rk_bridge copies `req_lba` into its own clock domain every clock without a
  synchroniser (it assumes the LBA is stable before the request) and matches it against the read-ahead
  slots one clock after it sees the request.  If the request arrived a bridge clock before a changed
  LBA bit, the previous block's slot matched and the emulator served a stale sector: corrupt ROM data.
  The window is the difference of two unconstrained routes (asynchronous clock groups), so it changed
  with every placement.  Measured on the routed designs, the low LBA bits' delay against `rd_req`
  (weighted by how often each bit changes): fix 0.03, fix second placement 0.09, bdcb00b 0.15,
  af64241 0.29, e7ef9d8 0.97 -- the same order as their boot results (10/10, 10/10, 1/5, 3/23, 0/12).
- Test on the board without a build: the module's read-ahead for CMD18 switched off (m65io
  `M65IO_NOPF18=1`, one run): the failing af64241 bitstream booted 10 of 10 (3 of 23 with it on).
- Fix (release 3f0f6f6): the LBA advances when the previous block ends, a byte time before the next
  request.  `sim/spi` checks that `req_lba` is stable for 100 ns before `rd_req` rises (the old
  emulator fails it at every CMD18 block).  Board: 10 of 10 under both placements (table above).
- Board, 3f0f6f6 builds (2026-12-11, rig criteria fixed before the loads): the default id 10 of 10 under
  both placements (firmware screen at 3 s, welcome at 11 s, 122-124 card reads); 0x0A 10 of 10 (the
  original logo screen, welcome at 14 s).  On the 0x0A build: SPACE -> system menu, N -> NextBASIC,
  `print 6*7` -> 42; `core x16` straight from it shows the X16 prompt, then the MEGA65; 20 minutes
  idle at the system menu (frames every minute): NextZXOS's screen saver from about 4 minutes on,
  status counters unchanged (3 machine resets, video running).
- Build times 18-45 min each (4 threads, one build at a time).
- The machine id is applied after synthesis since release af64241 (`k325t/machine_id.tcl`): a 0x1A
  synthesis differs from the 0x0A one in about 1,900 cells (the nextreg read multiplexer merges into
  the cpu logic); with the id applied afterwards every id gets the same netlist plus three LUTs.

## Flash

S25FL128L, 16 MB.  Slot 0 at 0x000000 = MEGA65 (about 7.83 MB), slot 1 at 0x800000 = X16 (4 KB of
$FF + 4,780,532 bytes, ends at 0xC903F4).  Free behind it: 3,603,980 bytes.  This core needs about
4.6 MB: **it does not fit**; it is loaded over JTAG.
