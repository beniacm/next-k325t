# Files from the MEGA65 K325T port

Copied from https://github.com/beniacm/x16-k325t (`k325t/vhdl/`, commit 2befc4b; `rk_bridge.vhdl` from
commit 89cd98b), which took them from the K325T fork of mega65-core
(https://github.com/beniacm/mega65-core-k325t-cm4, commit 2d8929ec7); see that repository's
`k325t/vhdl/SOURCES.md` for their history.  Licence: LGPL-3 (`LICENSE-mega65-core.txt`: "Unless
otherwise marked, the VHDL source files of the MEGA65 are released under the GNU Lesser General Public
License"); our changes here are under the same licence.

| file | use | change here |
|---|---|---|
| `rk_bridge.vhdl` | SPI service bridge to the Linux module | none |
| `rk_iprog.vhdl` | IPROG (warm boot into a flash address) via ICAPE2 | none |
| `sd_emu.vhdl` | SPI-mode SDHC card emulator | four generics, each off by default (= the file as copied), all on for this core; marked `next-k325t` in the file. MISO_ON_FALL: MISO changes at the falling SCK edge (the core's SPI master samples at the falling edge of its pin SCK). CS_GATE: SCK is ignored while the card is deselected (the core has a second SD card and an SPI flash on the same SCK / MOSI; a CMD0 to the other card reset the emulator). MULTI_READ: CMD18 READ_MULTIPLE_BLOCK until CMD12, one server request per block (the firmware reads its data with CMD18); the LBA of the next block advances when the previous block ends, a byte time before the request rises (the bridge samples the LBA in its own clock domain when it sees the request; advancing both together made it serve a stale cached sector). REGISTERS: CMD9 SEND_CSD / CMD10 SEND_CID answered with a data block (constant SDHC CSD v2.0, 32 GB; constant CID; the system's card driver reads the CSD at init); the response queue grew from 6 to 22 bytes |
