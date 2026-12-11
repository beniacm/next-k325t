# The Next-compatible core and the Linux module: bridge interface

`rk_bridge` (`third_party/mega65-k325t/rk_bridge.vhdl`), SPI slave, mode 0, as for the MEGA65 and X16
cores (harness README, "rk_bridge SPI protocol").  Core id **6** (STATUS byte 52).  This file lists what
the Next core uses.  Interface version (STATUS 65): 1.

## Frames

| cmd | use |
|---|---|
| `01` STATUS | bytes 60..71 below |
| `10`-`16` SD | the SD card emulator on the Next's SD0 (`sd_emu`, MISO_ON_FALL): SD_PUT `10`, SD_GET `11`, SD_WACK `12`, read error `13`, SD_PREF `14`, SD_INVAL `15`, SD_WNAK `16` |
| `30` INPUT | ctrl b0 = hold the machine in its power-on reset; b1 = NMI (multiface) button (the MEGA65's RESTORE bit); b3 = drive (divMMC) button; b2, b4-b7 ignored (m65d uses them for the MEGA65: CAPS LOCK, cursor keys, SD hide, Ethernet remote).  No reset button bit: soft / hard reset are F4 / F1 on the PS/2 keyboard |
| `60` IPROG | core switching (as the X16) |
| `90` CORE_PUT | mailbox frame (below), only while STATUS 61 > 0 |

## CORE_PUT sub-commands

| sub | data |
|---|---|
| `02` KEYS | PS/2 set-2 scancode bytes, E0 / F0 prefixes included (the core's own keymap, F-keys, NMI keys) |
| `03` MOUSE | groups of 4 bytes: buttons (b0 left, b1 right, b2 middle), dx, dy (signed, up > 0), dz (signed, low 4 bits) |
| `05` PADS | present mask, then 2 x (lo, hi): bits 0..11 = right left down up B C A start Y Z X mode (1 = pressed), left then right joystick |
| `06` DIAG | one byte: b0 = HDMI audio DC blocker bypassed (the official path; diagnosis, 0 after configuration) |

## STATUS bytes

| byte | content |
|---|---|
| 51 | core capabilities: 0x80 (b7 valid, b0 = 0: no Linux picture receiver) |
| 52 | core id 6 |
| 60 | b0 SD card initialised, b1 HDMI clocks valid, b2 machine in reset, b3 hard reset, b5:4 cpu speed, b6 60 Hz, b7 INPUT ctrl b0 |
| 61 | mailbox slots free (0..2) |
| 62 | last SD command |
| 63 | mailbox frames parsed (wraps) |
| 64 | 'N' |
| 65 | interface version 1 |
| 66-67 | VSYNC count |
| 68 | b5:3 video mode, b2:0 machine timing |
| 69 | SD command count (wraps) |
| 71 | dropped mailbox sub-commands (wraps) |
| 72-83 | reset diagnosis, 16-bit saturating counters (big endian), cleared by configuration only: MMCM lock drops, INPUT ctrl b0 assertions, SW3 presses, hard-reset requests, machine reset entries, CLK_28 cycles with the audio mix at 0 outside a reset |
| 84 | b0 = audio DC blocker bypassed (DIAG); b1 = the contended 3.5 MHz register runs on the phase-advanced CLK_7A (generic CPU3M5_ADV); the cpu speed itself is in the flags byte |
