-- tb_spi_sd.vhd (next-k325t): the core's SPI master (serial/spi_master.vhd, clocked by the cpu clock,
-- sck / mosi registered as in zxn_system) against the SD card emulator (sd_emu, 140 MHz, SYNC_IN) at
-- each cpu speed.  Sends CMD0 and CMD8 as the boot ROM does (a byte per port write, $FF reads to clock
-- the answer) and checks R1 = $01 and the R7 echo 00 00 01 AA.
-- Then CMD55 + ACMD41 (R1 00) and a CMD0 sent while this card is deselected (another device on the
-- bus): CMD58 must still answer R1 00.  Then CMD18 from block $10: three blocks with the right data,
-- then CMD12.  Control control_mr: MULTI_READ = false must fail.  CMD9 (SEND_CSD): R1 00, data token,
-- 16 bytes: CSD v2.0 (byte 0 = 40), C_SIZE 65535 (32 GB), CRC16 over the 16 bytes computed here and
-- compared with the card's; CRC7 of the first 15 bytes in byte 15.  Control control_reg: REGISTERS =
-- false must fail.
-- Pass: "SPI SD PASS" with MISO_ON_FALL = CS_GATE = true at 28, 14, 7 and 3.5 MHz.  Controls: MISO_ON_FALL
-- = false (the emulator's original MISO timing) and CS_GATE = false (it listened while deselected) must
-- each fail.
--
-- Copyright (C) 2026 next-k325t contributors
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;

entity tb_spi_sd is
   generic (MISO_ON_FALL : boolean := true; CS_GATE : boolean := true; MULTI_READ : boolean := true;
            REGISTERS : boolean := true);
end entity;

architecture sim of tb_spi_sd is
   signal clk_sd, clk_cpu : std_logic := '0';
   signal div : integer := 8;                       -- cpu clock = 28 MHz * 8 / div ... set per run
   signal spi_rd, spi_wr : std_logic := '0';
   signal mosi_dat, miso_dat : std_logic_vector(7 downto 0) := x"FF";
   signal sck, mosi, sck_q, mosi_q, miso : std_logic;
   signal cs_n : std_logic := '1';
   signal done : boolean := false;
   signal half : time := 17857 ps;
   -- a server: block n holds the byte (n + offset) mod 256 at offset, ready 2 us after each request
   signal rd_req, rd_ready : std_logic := '0';
   signal req_lba : unsigned(31 downto 0);
   signal req_seq : unsigned(7 downto 0);
   signal rbuf_addr : unsigned(8 downto 0);
   signal rbuf_data : std_logic_vector(7 downto 0) := x"00";
   signal srv_lba : unsigned(31 downto 0) := (others => '0');
   -- the bridge samples req_lba in its own clock domain when it sees rd_req: the LBA must be stable
   -- for some time before rd_req rises (here: 100 ns, a few bridge clocks plus routing)
   signal lba_ok  : boolean := true;
begin
   process (rd_req)
   begin
      if rising_edge(rd_req) and req_lba'last_event < 100 ns then
         report "   req_lba changed " & time'image(req_lba'last_event) & " before rd_req rose";
         lba_ok <= false;
      end if;
   end process;
   process
   begin
      wait until rising_edge(clk_sd);
      if rd_req = '0' then
         rd_ready <= '0';
      elsif rd_ready = '0' then
         wait for 2 us;
         wait until rising_edge(clk_sd);
         if rd_req = '1' then srv_lba <= req_lba; rd_ready <= '1'; end if;
      end if;
   end process;
   process (clk_sd)
   begin
      if rising_edge(clk_sd) then
         rbuf_data <= std_logic_vector(resize(srv_lba + resize(rbuf_addr, 32), 8));
      end if;
   end process;

   clk_sd <= not clk_sd after 3571 ps when not done;
   process
   begin
      while not done loop
         clk_cpu <= '1'; wait for half; clk_cpu <= '0'; wait for half;
      end loop;
      wait;
   end process;

   spi : entity work.spi_master
   port map (
      i_CLK => clk_cpu, i_reset => '0', i_spi_rd => spi_rd, i_spi_wr => spi_wr,
      i_spi_mosi_dat => mosi_dat, o_spi_miso_dat => miso_dat,
      o_spi_sck => sck, o_spi_mosi => mosi, i_spi_miso => miso, o_spi_wait_n => open);

   process (clk_cpu)
   begin
      if rising_edge(clk_cpu) then
         sck_q <= sck; mosi_q <= mosi;
      end if;
   end process;

   emu : entity work.sd_emu
   generic map (SYNC_IN => true, MISO_ON_FALL => MISO_ON_FALL, CS_GATE => CS_GATE, MULTI_READ => MULTI_READ,
                 REGISTERS => REGISTERS)
   port map (
      clk => clk_sd, sd_cs_n => cs_n, sd_sclk => sck_q, sd_mosi => mosi_q, sd_miso => miso,
      rd_req => rd_req, wr_req => open, req_lba => req_lba, req_seq => req_seq,
      rd_ready => rd_ready, rd_error => '0', wr_ack => '0', wr_nak => '0', abort => '0',
      rbuf_addr => rbuf_addr, rbuf_data => rbuf_data, wbuf_we => open, wbuf_addr => open, wbuf_data => open,
      inited => open, cmd_count => open, last_cmd => open);

   process
      type bytes_t is array (natural range <>) of std_logic_vector(7 downto 0);
      variable ok : boolean := true;
      variable r : std_logic_vector(7 downto 0);
      variable r7 : bytes_t(0 to 3);
      procedure xfer(b : std_logic_vector(7 downto 0); rd : boolean; q : out std_logic_vector(7 downto 0)) is
      begin
         wait until rising_edge(clk_cpu);
         mosi_dat <= b;
         if rd then spi_rd <= '1'; else spi_wr <= '1'; end if;
         wait until rising_edge(clk_cpu);
         wait until rising_edge(clk_cpu);
         spi_rd <= '0'; spi_wr <= '0';
         for i in 1 to 24 loop wait until rising_edge(clk_cpu); end loop;
         q := miso_dat;
      end procedure;
      procedure cmd(c : bytes_t; nresp : integer; resp : out bytes_t) is
         variable q : std_logic_vector(7 downto 0);
         variable got : integer := 0;
      begin
         for i in c'range loop xfer(c(i), false, q); end loop;
         for i in 1 to 16 loop
            xfer(x"FF", true, q);
            if got > 0 or q /= x"FF" then
               resp(got) := q; got := got + 1;
               exit when got = nresp;
            end if;
         end loop;
      end procedure;
      variable rr : bytes_t(0 to 4);
      variable reg : bytes_t(0 to 17);
      variable crc16 : std_logic_vector(15 downto 0);
      variable crc7 : std_logic_vector(6 downto 0);
      variable fb : std_logic;
      variable q : std_logic_vector(7 downto 0);
   begin
      for sp in 0 to 3 loop
         half <= 17857 ps * (2 ** sp);
         wait for 1 us;
         cs_n <= '1';
         for i in 1 to 10 loop xfer(x"FF", false, q); end loop;
         cs_n <= '0';
         rr := (others => x"FF");
         cmd((x"40", x"00", x"00", x"00", x"00", x"95"), 1, rr);
         report "speed " & integer'image(28 / (2 ** sp)) & " MHz: CMD0 R1 = " & to_hstring(rr(0));
         if rr(0) /= x"01" then ok := false; end if;
         rr := (others => x"FF");
         cmd((x"48", x"00", x"00", x"01", x"AA", x"87"), 5, rr);
         report "   CMD8 R7 = " & to_hstring(rr(0)) & " " & to_hstring(rr(1)) & " " & to_hstring(rr(2)) & " " & to_hstring(rr(3)) & " " & to_hstring(rr(4));
         if rr(0) /= x"01" or rr(3) /= x"01" or rr(4) /= x"AA" then ok := false; end if;
         -- leave the idle state (CMD55 + ACMD41 -> R1 00), then a CMD0 to another device on the bus
         -- (this card deselected) must not reset it: CMD58 answers R1 00
         rr := (others => x"FF");
         cmd((x"77", x"00", x"00", x"00", x"00", x"65"), 1, rr);
         cmd((x"69", x"40", x"00", x"00", x"00", x"77"), 1, rr);
         report "   ACMD41 R1 = " & to_hstring(rr(0));
         if rr(0) /= x"00" then ok := false; end if;
         cs_n <= '1';
         cmd((x"40", x"00", x"00", x"00", x"00", x"95"), 1, rr);
         cs_n <= '0';
         rr := (others => x"FF");
         cmd((x"7A", x"00", x"00", x"00", x"00", x"FD"), 5, rr);
         report "   CMD58 after a CMD0 to another device: R1 = " & to_hstring(rr(0));
         if rr(0) /= x"00" then ok := false; end if;
         -- CMD9: the CSD as a data block
         rr := (others => x"FF");
         cmd((x"49", x"00", x"00", x"00", x"00", x"AF"), 1, rr);
         if rr(0) /= x"00" then ok := false; end if;
         q := x"FF";
         for i in 1 to 100 loop
            xfer(x"FF", true, q);
            exit when q = x"FE";
         end loop;
         if q /= x"FE" then ok := false; end if;
         for i in 0 to 17 loop xfer(x"FF", true, q); reg(i) := q; end loop;
         crc16 := (others => '0');
         for i in 0 to 15 loop
            for b in 7 downto 0 loop
               fb := crc16(15) xor reg(i)(b);
               crc16 := crc16(14 downto 0) & '0';
               if fb = '1' then crc16 := crc16 xor x"1021"; end if;
            end loop;
         end loop;
         crc7 := (others => '0');
         for i in 0 to 14 loop
            for b in 7 downto 0 loop
               fb := crc7(6) xor reg(i)(b);
               crc7 := crc7(5 downto 0) & '0';
               if fb = '1' then crc7 := crc7 xor "0001001"; end if;
            end loop;
         end loop;
         report "   CMD9 CSD " & to_hstring(reg(0)) & " C_SIZE " & to_hstring(reg(7)) & to_hstring(reg(8)) &
                to_hstring(reg(9)) & " CRC16 card " & to_hstring(reg(16)) & to_hstring(reg(17)) & " computed " &
                to_hstring(crc16) & " CRC7 byte " & to_hstring(reg(15));
         if reg(0) /= x"40" or reg(7) /= x"00" or reg(8) /= x"FF" or reg(9) /= x"FF" or
            reg(16) & reg(17) /= crc16 or reg(15) /= crc7 & '1' then
            ok := false;
         end if;
         -- CMD18 from block $10: three blocks (start token, first two data bytes checked), CMD12
         rr := (others => x"FF");
         cmd((x"52", x"00", x"00", x"00", x"10", x"FF"), 1, rr);
         if rr(0) /= x"00" then ok := false; end if;
         for blk in 0 to 2 loop
            for i in 1 to 4000 loop
               xfer(x"FF", true, q);
               exit when q = x"FE";
            end loop;
            xfer(x"FF", true, q);  rr(1) := q;
            xfer(x"FF", true, q);  rr(2) := q;
            for i in 3 to 513 loop xfer(x"FF", true, q); end loop;   -- rest + CRC
            report "   CMD18 block " & integer'image(blk) & ": " & to_hstring(rr(1)) & " " & to_hstring(rr(2));
            if rr(1) /= std_logic_vector(to_unsigned(16 + blk, 8)) or rr(2) /= std_logic_vector(to_unsigned(17 + blk, 8)) then
               ok := false;
            end if;
         end loop;
         rr := (others => x"FF");
         cmd((x"4C", x"00", x"00", x"00", x"00", x"61"), 1, rr);
         report "   CMD12 R1 = " & to_hstring(rr(0));
         cs_n <= '1';
      end loop;
      ok := ok and lba_ok;
      if ok then report "SPI SD PASS"; else report "SPI SD FAIL"; end if;
      done <= true;
      wait for 100 ns;
      if ok then finish(0); else finish(1); end if;
      wait;
   end process;
end architecture;
