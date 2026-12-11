# The Next-compatible core on the K325T board

The upstream FPGA core 3.02.04 (issue 5 / KS3 configuration, vendored unchanged in
`third_party/zxnext`, see `README.md`) with board files for the QMTech XC7K325T core board on the CM4
carrier with a Radxa CM3 module.  The module serves the SD card, keyboard, mouse and joysticks over
the SPI bridge and loads the bitstream over JTAG (no flash slot).

## Design

`k325t/rtl/zxnext_k325t_top.vhd` = `k325t/rtl/zxn_system.vhd` (the machine: the official core, block
RAM, SD card emulator, PS/2 device, mouse and joystick inputs) + clocks + HDMI + the module bridge.

| block | source | notes |
|---|---|---|
| machine | `third_party/zxnext/src` | unchanged; generics as the upstream issue 5 top (board issue 3, g_option FFF2), machine id 0x1A |
| RAM | `k325t/rtl/zxn_ram.vhd` | block RAM, `RAM_KB` = 1024 (256 RAMB36); the SRAM's one-cycle timing, no wait states |
| SD card | `third_party/mega65-k325t/sd_emu.vhdl` | SPI-mode SDHC emulator on SD0 (MISO_ON_FALL, CS_GATE, MULTI_READ); SD1 empty |
| keyboard | `k325t/rtl/zxn_ps2_dev.vhd` | PS/2 set-2 bytes from the module into the core's own PS/2 decoder (keymap, F-keys, NMI keys as official) |
| mouse, joysticks | `k325t/rtl/zxn_mailbox.v` | CORE_PUT frames: mouse packets accumulated as ps2_mouse.v; MD-pad order bits per port |
| HDMI | official `hdmi_frame` + encoder, `hdmi_plle2` | frame-locked to the machine's timing (see Clocks); `k325t/rtl/hdmi_out_k325t.vhd` serialises on J11 |
| bridge | `third_party/mega65-k325t/rk_bridge.vhdl`, `k325t/rtl/rk_bridge_zxn.vhdl` | core id 6, STATUS 51 = 0x80, IPROG (command 0x60); `doc/bridge-zxn.md` |
| not present | | VGA / RGB, audio DACs, expansion bus, ESP, Pi GPIO, RTC, tape, SPI flash (reads $FF) |

Clocks:

| clock | frequency | used by |
|---|---|---|
| CLK_28 / 28n / 14 / 7 | 28 / 28 / 14 / 7 MHz (one MMCM, VCO 700 MHz) | the machine; fixed in every video mode (the official board reprograms it for VGA 1-6) |
| cpu clock | 3.5 (contended) / 7 / 14 / 28 MHz | BUFGMUX_1 cascade as official |
| CLK_SD | 140 MHz | SD emulator |
| HDMI pixel / x5 | 27.043 (48K 50 Hz), 26.654 (128K 50), 26.367 (Pentagon), 26.660 (48K 60), 26.192 MHz (128K 60) | PLL -> MMCM -> PLL from CLK_28, DRP per machine timing; 720x576 (864x625 total) at 50 Hz, 720x480 (858x525) at 60 Hz |
| clkbr | 162.5 MHz (second MMCM) | bridge SPI front end |

HDMI runs in every video mode (the official top stops it in VGA 2..6).  The nine former BT.656 pins of
the module are unused; the build refuses a port on one of them unless it is an input.

## Module side

Harness repository (https://github.com/beniacm/mega65-k325t-cm4; the Next-compatible core's module
support is in its tag `rig-2026-12-11b`): `rockchip/m65io.c` serves core 6 its own card image FILE
(`M65_ZXN_IMAGE`, default `/root/m65/zxnext/card.img`; read / write; writes outside it refused with
SD_WNAK; CMD18 block requests feed the read-ahead).  Core ids m65io does not know get no card, visibly
(log line, `nocard_*` counters).  `rockchip/m65zxn.py` + `zxnkeys.py`: keys, mouse, pads and the
commands of m65d on core 6; `rockchip/m65zxncard.py`: file operations on the image (the core is held
in reset while Linux writes).

Special keys (the core's default PS/2 keymap): F3 50/60 Hz, F4 soft reset, F8 cpu speed, F9 / Left Win
NMI button (a tap = multiface), F10 / Right Win drive button (divMMC NMI); F1 hard reset, F2
scandoubler and F7 scanlines only as NMI + 1 / 2 / 7 (m65d: `zxn hard_reset`, `zxn scandoubler`,
`zxn scanlines`).  A hard reset restarts the core's power-on reset (HARD_RESET_IPROG = false): the
official board reloads its core from flash, which here holds other cores.

## Card

`tools/zxn_card.py build <source dir> <out.img> --size-mb N [--overlay dir]... [--exclude path]...`:
an MBR with one FAT32 partition (LBA 2048), sparse, every file contiguous (checked).  The content is
not part of this repository.  TBBLUE.TBU (the firmware's core updater) is left out: this board's
configuration flash is not the core's.

## Build

`k325t/build.sh [name]` (Vivado 2025.2.1, 4 threads, nice 19; needs the official repository at
dc8d764 for the Xilinx HDMI-clock DRP sources, `ZXNEXT_UPSTREAM`).  `ZXN_GENERICS="-generic
SD_SERVICE=0 -generic HDMI_TEST=1"` = the bring-up build (card requests stay in the FPGA, colour bars
over the left 96 pixels).  Margin targets setup >= +0.2 ns, hold >= +0.03 ns by over-constraint
(NOTES.md, Build).  ZXN_CPUCLK_BAD=1 builds the deliberately bad control of the contended clock,
ZXN_PLACE_DIRECTIVE a second placement (NOTES.md, Boot reliability).  ZXN_MACHINE_ID sets the machine id
(nextreg 0x00, default 0x1A).  Synthesis always uses the upstream id 0x0A; `k325t/machine_id.tcl`
applies the id to the netlist after opt_design (three LUTs in front of the nextreg read register), so
every id gets the same synthesized netlist (NOTES.md, "Machine id 0x1A builds").

## Tests

| bench | what | control |
|---|---|---|
| `sim/spi/run.sh` | the core's SPI master against sd_emu: CMD0 / CMD8 at 28 / 14 / 7 / 3.5 MHz, chip select, CMD18 | `control` (MISO timing), `control_cs`, `control_mr`: FAIL |
| `sim/boot_vl` | zxn_system on Verilator: the boot ROM reads TBBLUE.FW from a card (generated, or an image file from zxn_card.py) | `control` (reads withheld): FAIL |
| `tools/test_zxn_card.sh` | the card builder: content, overlay, excludes, contiguity | a fragmented file: `check` exits 1 |
