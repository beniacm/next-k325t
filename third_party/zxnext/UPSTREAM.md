# Upstream core sources (subset, unchanged)

Source: the ZX Spectrum Next project's FPGA core, https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA,
branch `30204`, commit `dc8d76419a6968d6c93bfa5f62231a40ad8b4221` ("CORE VERSION 3.02.04", 2026-05-28),
directory `cores/zxnext/`.

Copied byte for byte: the files of the issue 5 Vivado project
(`synth-zxnext/zxnext-issue5/zxnext-issue5.xpr`) under `src/`, without
- `pll/A7-Issue-5/clk_hdmi/*`, `pll/A7-Issue-5/clk_system/*`, `pll/A7-Issue-5/system_mmcme2.v`: Xilinx
  XAPP888 code under the Xilinx licence; the build reads the `clk_hdmi` files from an upstream checkout
  (`ZXNEXT_UPSTREAM`), the system clock is our own MMCM;
- `zxnext_pins_issue5.xdc` (pins of the original board);
- the six Xilinx IP memories (`*.xcix`), replaced by `k325t/rtl/zxn_ip_mem.vhd`;
plus `src/ram/init/none.bin.txt` (dpram2's default init file name, read by synthesis), `COPYING`,
`changelog.md`, `nextreg.txt`, `ports.txt` (all from `cores/zxnext/`) and `LICENSE` (repository root).
`src/zxnext_top_issue5.vhd` is kept as the reference the board files are derived from; it is not built.
This file (`UPSTREAM.md`) is the only one here that is not upstream's.

Licences: GPL-3.0-or-later (file headers, `COPYING`, `LICENSE`); BSD-style headers on the T80N CPU,
YM2149, `ram/dpram*.vhd`, `ram/sdpram.vhd`, `ram/tdpram.vhd`, `serial/spi_master.vhd`,
`video/hdmi/xilinx/hdmi_out_xilinx_a7.vhd`; no header (repository GPL-3.0): `audio/dac.vhd`,
`rom/bootrom*.vhd`, `video/hdmi/{encoder,hdmi,hdmidelay}.vhd`, `video/hdmi/hdmidataencoder.v`.

The boot ROM image inside `rom/bootrom.vhd` is part of the upstream repository.  Not here and never
added: the firmware (TBBLUE.FW), NextZXOS, its ROMs, esxDOS, the system distribution.
