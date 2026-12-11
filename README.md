# next-k325t

A Next-compatible core for the QMTech XC7K325T core board ("K325T") on a CM4-format carrier with a
Radxa CM3 module.  The FPGA holds the upstream core 3.02.04 (issue 5 configuration) unchanged, with
board files around it: 1 MB of block RAM, an SD card emulator, a PS/2 keyboard device, mouse and
joystick inputs, and HDMI with audio, frame-locked to the machine's timing.  The Linux module serves
the SD card (an image file), feeds keyboard, mouse and pads, and loads the bitstream over JTAG; the
core has no flash slot (it does not fit beside the MEGA65 and X16 cores).  The module-side daemons,
the core registry and the browser viewer are in the harness repository,
https://github.com/beniacm/mega65-k325t-cm4.

The core is built from the upstream project's published FPGA sources (named in "Sources and
licences"); it is not affiliated with SpecNext Ltd and is not their product.  This repository adds no
title, logo or text of its own to the picture, and holds no firmware, ROM or system software.

## Known-good set

| part | version |
|---|---|
| this repository | branch `release` |
| upstream core | https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA branch `30204`, commit dc8d764 (core 3.02.04); the files used are in `third_party/zxnext`, the build also needs a checkout for the Xilinx HDMI clock files |
| harness, `rockchip/` daemons | https://github.com/beniacm/mega65-k325t-cm4, the release that adds this core (next release after tag `rig-2026-12-11`) |
| system distribution | the official System/Next distribution 26.11a (firmware 1.46, NextZXOS 2.10a), https://gitlab.com/thesmog358/tbblue; not included |
| bitstream | built from this tree with `k325t/build.sh` (below): configuration data md5 6931c6ea3dd29daaf4328200735a504e, WNS +0.391 ns, WHS +0.101 ns; with `ZXN_PLACE_DIRECTIVE=AltSpreadLogic_medium` efc4c56cbf6d4be6d390fe7fcfaffd4e, +0.257 / +0.102 ns (not included) |
| bridge | core id 6 (STATUS 52), interface version 1 (STATUS 65), capabilities STATUS 51 = 0x80 |
| machine id | nextreg 0x00 = 0x1A |

## Measured on the board (one K325T + Radxa CM3, December 2026)

- Firmware 1.46 starts from the card ("Core 3.02.04" on its screen), NextZXOS 2.10a reaches its menu
  after the first-boot welcome.  Keyboard input (the viewer's PC keys, m65d's `type`), a .nex program
  from the card, BEEP over HDMI audio, own files in CAT, the NMI menu, soft reset (F4).
- HDMI 720x576 at 50 Hz and 720x480 at 60 Hz, captured stable in the 128K/+3 (50 and 60 Hz), 48K (50
  and 60 Hz) and Pentagon timings; one HDMI pixel per 14 MHz sample (hi-res pixels 1:1), every machine
  line twice.
- Boot reliability (JTAG loads interleaved, no keys, frames every second to 40 s compared with reference
  frames): this tree's default build 10/10 to the NextZXOS welcome under each of the two placements
  (`ZXN_PLACE_DIRECTIVE` unset and `AltSpreadLogic_medium`), with the firmware's generic screen at 3 s
  and the welcome at 11 s; the same tree with `ZXN_MACHINE_ID=0x0A` 10/10.  On the 0x0A build also:
  keyboard (the system menu, NextBASIC, `print 6*7` -> 42), switching to the X16 core and back.
  Earlier builds lost boots to two faults, both fixed and both in `NOTES.md`: an untimed contended
  3.5 MHz clock ("Boot reliability") and a race in the SD card emulator's multi-block read ("Boot
  failures: the CMD18 LBA race").

Not measured on the board: the mouse and joysticks; a 60-minute run at the menu and sound on this
tree's builds (BEEP over HDMI audio, a .nex program from the card, own files in CAT, the NMI menu and
soft reset were measured on builds of 9 December).

## Known limits and open questions

- RAM 1 MB (768 KB free to the system), not 2 MB: the K325T has 445 block RAMs, 2 MB would need 512;
  DDR3 for the upper half is not started.
- Not present: VGA / RGB output, audio DACs, expansion bus, ESP WiFi, Pi GPIO header, RTC, tape, the
  membrane keyboard, the configuration SPI flash (reads $FF), the second SD card.
- Hard reset (F1) restarts the core's power-on reset; the core's keymap has no PS/2 key for it, so on
  the board a hard reset means reloading the core.
- Audio: one build before the clock fix showed short spikes (1-3 samples, about -6144) at machine
  resets; cause open, probably the untimed contended clock; not yet re-measured on this tree's builds.
- After almost every JTAG load of this core the module's m65io reports "requested rate unreliable"
  (good and bad builds alike); not understood.
- Static timing cannot see every fault of this design (the two boot faults above both met timing).
  Check a new build with a boot count on the board: a temporary line in the core registry
  (`nexttest 6 jtag:/root/m65/bit/<file> @list ...`) and about ten loads, each watched to the system's
  welcome page.

## Build

Vivado 2025.2.1 (xc7k325tffg676-1), a clone of the upstream repository at dc8d764:

```
git clone https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA zxn-upstream
git -C zxn-upstream checkout dc8d76419a6968d6c93bfa5f62231a40ad8b4221
ZXNEXT_UPSTREAM=$PWD/zxn-upstream VIVADO=<Vivado>/bin/vivado k325t/build.sh
```

Output: `build/bit/zxnext_k325t_radxacm3.bit` and the reports.  4 threads at nice 19; the script
waits while the load average or the number of running Vivado processes is high (`MAX_LOAD`,
`MAX_VIVADO`).  This tree's default build: 45 min (4 threads), all timing met with WNS +0.391 ns and WHS
+0.101 ns; 11,139 LUTs, 7,838 registers, 280 of 445 RAMB36, 0 critical warnings; `.bit` 4,881,869
bytes.  `ZXN_CPUCLK_BAD=1` builds the broken control,
`ZXN_PLACE_DIRECTIVE` a second placement.  The core reports machine id 0x1A (nextreg 0x00);
`ZXN_MACHINE_ID` sets another value.  Details: `doc/k325t_board.md`, `NOTES.md` ("Build").

## Loading

The bitstream goes to `/root/m65/bit/` on the module and gets one line in the harness's core registry
`/root/m65/cores.conf`:

```
next  6  jtag:/root/m65/bit/zxnext_k325t_radxacm3.bit  Next-compatible core
```

The module loads it over a JTAG cable on one of the carrier's USB ports: a Xilinx Platform Cable USB
II, or (with the harness's next release) a Digilent cable through openFPGALoader.  See the harness
README, "Cores loaded over JTAG from the module".  A JTAG core is gone after a power cycle (flash slot
0 boots).

## The SD card

The user supplies the official system distribution; nothing of it is in this repository.  Build the
card image on the PC and copy it to the module (the harness's `M65_ZXN_IMAGE`, default
`/root/m65/zxnext/card.img`):

```
git clone https://gitlab.com/thesmog358/tbblue distro
python3 -I tools/zxn_card.py build distro card.img --size-mb 1024 --exclude TBBLUE.TBU [--overlay <own files>]
python3 -I tools/zxn_card.py check card.img
```

One FAT32 partition, every file contiguous (checked); dot-directories such as `.git` are not copied.
TBBLUE.TBU, the firmware's core updater, is left out: this board's configuration flash does not hold
this core.

## Simulate and test

| bench | what | needs |
|---|---|---|
| `sim/spi/run.sh [pass\|control\|control_cs\|control_mr\|control_reg]` | the core's SPI master against the SD emulator at 28 / 14 / 7 / 3.5 MHz | GHDL |
| `sim/audio/run.sh [pass\|control\|control_glitch\|control_hold]` | the HDMI audio DC blocker | GHDL |
| `sim/boot_vl/build.sh`, `sim/boot_vl/run.sh [pass\|control\|full]` | the machine on Verilator: the boot ROM reads TBBLUE.FW from a card | GHDL with `--synth`, Verilator 5, a TBBLUE.FW (`ZXN_TBBLUE_FW`) or a card image (`ZXN_CARD_IMG`) |
| `tools/test_zxn_card.sh <work dir>` | the card builder, with a fragmented-file control | mkfs.fat (dosfstools >= 4.2), mtools |

Every control must FAIL.  Work files go to `sim/out/` (`ZXN_SIM_DIR`).  `tools/capture_check.py`
checks that a captured frame of the `HDMI_TEST=2` pattern is 1:1.

## Not in this repository

- The system distribution: firmware (TBBLUE.FW), NextZXOS, its ROMs, esxDOS, card images, programs.
- The upstream Xilinx XAPP888 clock files (read from the upstream checkout at build time), the
  original board's pin constraints, the Xilinx IP memories (replaced by `k325t/rtl/zxn_ip_mem.vhd`).
- Bitstreams, checkpoints, captures.

## Layout

| path | content |
|---|---|
| `third_party/zxnext/` | the upstream core files, unchanged (`UPSTREAM.md`) |
| `third_party/mega65-k325t/` | bridge, IPROG and SD emulator from the MEGA65 K325T port (`SOURCES.md`) |
| `k325t/rtl/` | board top, machine wrapper (`zxn_system.vhd`), RAM, PS/2 device, mailbox, DC blocker, HDMI output |
| `k325t/xdc/`, `k325t/build.sh`, `k325t/build.tcl` | constraints and the non-project Vivado build |
| `sim/` | benches; `sim/lib/`: simulation-only copies of three upstream files |
| `tools/` | card image builder and its test, capture check |
| `doc/` | `k325t_board.md` (design, clocks, module side, build, tests), `bridge-zxn.md` (the FPGA <-> module interface) |
| `NOTES.md` | decisions, measurements, open questions |

## Sources and licences

The repository as a whole: GPL-3.0 (`LICENSE`).  Our files are GPL-3.0-or-later where their header
says so, otherwise GPL-3.0.

| part | origin | licence |
|---|---|---|
| `third_party/zxnext/` | the ZX Spectrum Next project's FPGA core, https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA, branch `30204`, commit dc8d764 (core 3.02.04), `cores/zxnext/`, unchanged | GPL-3.0-or-later (`COPYING`, `LICENSE`, file headers); BSD-style headers on T80N, YM2149, some RAM and SPI files (`UPSTREAM.md`) |
| `k325t/rtl/zxn_system.vhd`, `zxnext_k325t_top.vhd` | derived from upstream's `zxnext_top_issue5.vhd` (changes listed in their headers) | GPL-3.0-or-later |
| `k325t/rtl/hdmi_out_k325t.vhd`; `sim/lib/` | copies of upstream files with small changes (listed in each header) | as the upstream file (BSD-style / GPL-3.0-or-later) |
| `third_party/mega65-k325t/` | https://github.com/beniacm/mega65-core-k325t-cm4 (fork of https://github.com/MEGA65/mega65-core) via https://github.com/beniacm/x16-k325t (`SOURCES.md`) | LGPL-3.0 (`LICENSE-mega65-core.txt`) |
| `k325t/rtl/rk_bridge_zxn.vhdl`, `zxn_mailbox.v` | adapted from https://github.com/beniacm/x16-k325t | GPL-3.0 |
| all other files | this repository | GPL-3.0 (`LICENSE`), GPL-3.0-or-later where the header says so |

What we changed against upstream: nothing in `third_party/zxnext`; the board top and machine wrapper
replace the original board's top level (SRAM -> block RAM, SD card -> emulator, keyboard / mouse /
joysticks from the module, fixed 28 MHz system clock, HDMI in every video mode, a timed and
phase-advanced contended 3.5 MHz clock, HDMI audio DC blocker, reset diagnosis counters, machine id
0x1A).
