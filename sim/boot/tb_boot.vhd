-- tb_boot.vhd (next-k325t): boot smoke test of zxn_system (the official 3.02.04 core with its boot
-- ROM, block RAM and the SD card emulator).  The bench plays the Linux module's SD service: it serves
-- the emulator's read requests from a card image (card.sectors, made by mkcard.py).
--
-- Pass criteria (fixed before the first run, NOTES.md "Simulation"):
--   C1  the card sees CMD0
--   C2  a read of sector 0 (the MBR) is served
--   C3  at least 16 more reads are served after it
--   C4  a read of the first sector of TBBLUE.FW is served (FW_LBA, from card.expect)
-- within TLIMIT_MS of simulated time.  Reported, not a criterion: the boot ROM switched off.
-- WITHHOLD = true is the control: the same bench, but no read is ever answered (the card answers
-- $FF for ever after a read command); it must FAIL.
--
-- Copyright (C) 2026 next-k325t contributors
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use std.env.all;

entity tb_boot is
   generic (
      CARD      : string  := "card.sectors";
      FW_LBA    : integer := 0;
      WITHHOLD  : boolean := false;
      TLIMIT_MS : integer := 1500;
      SERVE_US  : integer := 20;           -- module latency per sector
      RAM_KB    : integer := 1024;
      SCREEN_FILE : string := "screen.hex"
   );
end entity;

architecture sim of tb_boot is
   constant STEP : time := 3571428 fs;      -- half a 140 MHz period; CLK_28 = 10 steps

   signal CLK_28, CLK_28_n, CLK_14, CLK_7, CLK_CPU, CLK_SD : std_logic := '0';
   signal cpu_speed : std_logic_vector(1 downto 0);
   signal cpu_contend, cpu_clk_lsb : std_logic;
   signal rst_in : std_logic := '1';

   signal sd_rd_req, sd_wr_req : std_logic;
   signal sd_lba : unsigned(31 downto 0);
   signal sd_seq : unsigned(7 downto 0);
   signal sd_rd_ready : std_logic := '0';
   signal sd_rbuf_addr : unsigned(8 downto 0);
   signal sd_rbuf_data : std_logic_vector(7 downto 0) := x"00";
   signal sd_cmd_count, sd_last_cmd : unsigned(7 downto 0);
   signal sd_wr_ack : std_logic := '0';

   type sector_t is array (0 to 511) of std_logic_vector(7 downto 0);
   type sectors_t is array (natural range <>) of sector_t;
   type lbas_t is array (natural range <>) of integer;
   constant MAXS : integer := 2048;

   signal rbuf : sector_t := (others => x"00");
   signal served, served_after0 : integer := 0;
   signal saw_cmd0, saw_lba0, saw_fw : boolean := false;
   signal finished : boolean := false;
   type screen_t is array (0 to 16383) of std_logic_vector(7 downto 0);
   signal screen : screen_t := (others => x"00");
begin

   -- all clocks from one process: aligned edges in the same delta cycle
   process
      variable n : integer := 0;
      variable c28, c14, c7, csd, cont, cpu : std_logic := '0';
      variable sel : std_logic_vector(1 downto 0) := "00";
      function pick(s : std_logic_vector(1 downto 0); a, b, c, d : std_logic) return std_logic is
      begin
         case s is
            when "00" => return a;
            when "01" => return b;
            when "10" => return c;
            when others => return d;
         end case;
      end function;
   begin
      while not finished loop
         csd := not csd;
         if n mod 5 = 0 then
            c28 := not c28;
            if c28 = '1' and (n / 5) mod 2 = 0 then
               if (n / 10) mod 2 = 0 then c14 := '1'; else c14 := '0'; end if;
               if (n / 20) mod 2 = 0 then
                  c7 := '1';
                  -- official top: the contended 3.5 MHz clock, a register on CLK_7
                  if cpu_clk_lsb = '1' and cpu_contend = '0' then
                     cont := '0';
                  elsif cpu_clk_lsb = '0' then
                     cont := '1';
                  end if;
               else
                  c7 := '0';
               end if;
            end if;
         end if;
         -- glitch-free cpu clock selection (as the BUFGMUX tree): switch while both clocks are low
         if cpu_speed /= sel and pick(sel, cont, c7, c14, c28) = '0' and pick(cpu_speed, cont, c7, c14, c28) = '0' then
            sel := cpu_speed;
         end if;
         cpu := pick(sel, cont, c7, c14, c28);
         CLK_SD <= csd; CLK_28 <= c28; CLK_28_n <= not c28; CLK_14 <= c14; CLK_7 <= c7; CLK_CPU <= cpu;
         n := n + 1;
         wait for STEP;
      end loop;
      wait;
   end process;

   rst_in <= '1', '0' after 2 us;

   dut : entity work.zxn_system
   generic map (RAM_KB => RAM_KB)
   port map (
      CLK_28 => CLK_28, CLK_28_n => CLK_28_n, CLK_14 => CLK_14, CLK_7 => CLK_7, CLK_CPU => CLK_CPU,
      CLK_SD => CLK_SD, rst_in => rst_in,
      cpu_speed => cpu_speed, cpu_contend => cpu_contend, cpu_clk_lsb => cpu_clk_lsb,
      reset_hard_req => open, flashboot_req => open, flashboot_coreid => open,
      reset_hard_active => open, reset_active => open,
      btn_reset => '0', btn_multiface => '0', btn_drive => '0',
      kbd_valid => '0', kbd_byte => x"00", kbd_full => open,
      mse_valid => '0', mse_buttons => "000", mse_dx => x"00", mse_dy => x"00", mse_dz => x"0",
      joy_left => (others => '0'), joy_right => (others => '0'),
      sd_rd_req => sd_rd_req, sd_wr_req => sd_wr_req, sd_lba => sd_lba, sd_seq => sd_seq,
      sd_rd_ready => sd_rd_ready, sd_rd_error => '0', sd_wr_ack => sd_wr_ack, sd_wr_nak => '0',
      sd_rbuf_addr => sd_rbuf_addr, sd_rbuf_data => sd_rbuf_data,
      sd_wbuf_we => open, sd_wbuf_addr => open, sd_wbuf_data => open,
      sd_inited => open, sd_cmd_count => sd_cmd_count, sd_last_cmd => sd_last_cmd,
      uart0_rx => '1', uart0_tx => open,
      rgb => open, rgb_vs_n => open, rgb_hs_n => open, rgb_blank_n => open,
      video_50_60 => open, video_scanlines => open, video_mode => open, machine_timing => open,
      hdmi_reset => open, hdmi_pixel_en => open, hdmi_lock => open,
      audio_L => open, audio_R => open, hdmi_audio_en => open,
      xdna_load => open, xdna_shift => open, xdna_do => '0',
      xadc_reset => open, xadc_den => open, xadc_daddr => open, xadc_dwe => open, xadc_drdy => '0',
      xadc_di => open, xadc_do => (others => '0'), xadc_busy => '0', xadc_eoc => '0', xadc_eos => '0',
      xadc_convst => open
   );

   -- writes are acknowledged at once (none expected before the firmware runs)
   sd_wr_ack <= sd_wr_req;

   -- read buffer: synchronous read, as the bridge's block RAM
   process (CLK_SD)
   begin
      if rising_edge(CLK_SD) then
         sd_rbuf_data <= rbuf(to_integer(sd_rbuf_addr));
      end if;
   end process;

   -- the module's SD service
   process
      file f : text;
      variable l : line;
      variable lbas : lbas_t(0 to MAXS - 1);
      variable secs : sectors_t(0 to MAXS - 1);
      variable ns, lba, k : integer;
      variable hx : string(1 to 1024);
      variable last_seq : integer := -1;
      variable sec : sector_t;
      variable found : boolean;
      function hexv(c : character) return integer is
      begin
         if c >= '0' and c <= '9' then return character'pos(c) - character'pos('0');
         else return character'pos(c) - character'pos('a') + 10; end if;
      end function;
   begin
      ns := 0;
      file_open(f, CARD, read_mode);
      while not endfile(f) loop
         readline(f, l);
         read(l, lba);
         read(l, hx(1));            -- the blank
         read(l, hx);
         lbas(ns) := lba;
         for i in 0 to 511 loop
            secs(ns)(i) := std_logic_vector(to_unsigned(hexv(hx(2 * i + 1)) * 16 + hexv(hx(2 * i + 2)), 8));
         end loop;
         ns := ns + 1;
      end loop;
      file_close(f);
      report "bench: " & integer'image(ns) & " card sectors loaded, TBBLUE.FW at " & integer'image(FW_LBA);
      loop
         wait until rising_edge(CLK_SD);
         if sd_rd_req = '0' then
            sd_rd_ready <= '0';
         elsif to_integer(sd_seq) /= last_seq and not WITHHOLD then
            last_seq := to_integer(sd_seq);
            sd_rd_ready <= '0';
            lba := to_integer(sd_lba);
            found := false;
            for i in 0 to ns - 1 loop
               if lbas(i) = lba then sec := secs(i); found := true; exit; end if;
            end loop;
            if not found then sec := (others => x"00"); end if;
            wait for SERVE_US * 1 us;
            wait until rising_edge(CLK_SD);
            rbuf <= sec;
            wait until rising_edge(CLK_SD);
            sd_rd_ready <= '1';
            report "bench: served sector " & integer'image(lba) & " at " & time'image(now);
            if lba = 0 then saw_lba0 <= true; end if;
            if saw_lba0 and lba /= 0 then served_after0 <= served_after0 + 1; end if;
            if lba = FW_LBA then saw_fw <= true; end if;
            served <= served + 1;
         end if;
      end loop;
   end process;

   -- commands seen by the card
   process (CLK_SD)
      variable last : unsigned(7 downto 0) := (others => '0');
   begin
      if rising_edge(CLK_SD) then
         if sd_cmd_count /= last then
            last := sd_cmd_count;
            report "bench: card command " & integer'image(to_integer(sd_last_cmd)) & " at " & time'image(now);
            if sd_last_cmd = 0 then saw_cmd0 <= true; end if;
         end if;
      end if;
   end process;

   -- traces: nextreg writes, the SPI slave select register, and a shadow of bank 5 (ULA screen) for a
   -- picture of the boot ROM's screen at the end (screen.hex)
   process (CLK_28)
      alias nr_wr_en  is << signal .tb_boot.dut.zxnext.nr_wr_en  : std_logic >>;
      alias nr_wr_reg is << signal .tb_boot.dut.zxnext.nr_wr_reg : std_logic_vector(7 downto 0) >>;
      alias nr_wr_dat is << signal .tb_boot.dut.zxnext.nr_wr_dat : std_logic_vector(7 downto 0) >>;
      alias e7        is << signal .tb_boot.dut.zxnext.port_e7_reg : std_logic_vector(7 downto 0) >>;
      alias b5_we     is << signal .tb_boot.dut.zxnext.vram_b5_we : std_logic >>;
      alias b5_a      is << signal .tb_boot.dut.zxnext.vram_bank5_a0 : std_logic_vector(13 downto 0) >>;
      alias b5_d      is << signal .tb_boot.dut.zxnext.vram_b5_di : std_logic_vector(7 downto 0) >>;
      variable n_nr : integer := 0;
      variable last_e7 : std_logic_vector(7 downto 0) := x"FF";
   begin
      if rising_edge(CLK_28) then
         if nr_wr_en = '1' and n_nr < 600 then
            n_nr := n_nr + 1;
            report "bench: nextreg " & to_hstring(nr_wr_reg) & " <= " & to_hstring(nr_wr_dat) & " at " & time'image(now);
         end if;
         if e7 /= last_e7 then
            last_e7 := e7;
            report "bench: port e7 = " & to_hstring(e7) & " at " & time'image(now);
         end if;
         if b5_we = '1' then
            screen(to_integer(unsigned(b5_a))) <= b5_d;
         end if;
      end if;
   end process;

   -- end of run
   process
      alias bootrom_en is << signal .tb_boot.dut.zxnext.bootrom_en : std_logic >>;
      variable ok : boolean;
      file sf : text;
      variable sl : line;
   begin
      for t in 1 to TLIMIT_MS loop
         wait for 1 ms;
         if t mod 50 = 0 then
            report "bench: " & integer'image(t) & " ms, " & integer'image(served) & " reads served, bootrom_en " & std_logic'image(bootrom_en);
         end if;
         exit when saw_cmd0 and saw_lba0 and served_after0 >= 16 and saw_fw and t >= 10;
      end loop;
      ok := saw_cmd0 and saw_lba0 and served_after0 >= 16 and saw_fw;
      report "bench: C1 CMD0 " & boolean'image(saw_cmd0) & ", C2 sector 0 " & boolean'image(saw_lba0) &
             ", C3 reads after it " & integer'image(served_after0) & ", C4 TBBLUE.FW " & boolean'image(saw_fw) &
             ", boot ROM on " & std_logic'image(bootrom_en) & ", at " & time'image(now);
      file_open(sf, SCREEN_FILE, write_mode);
      for i in 0 to 6911 loop
         write(sl, to_hstring(screen(i)));
         writeline(sf, sl);
      end loop;
      file_close(sf);
      if ok then
         report "BOOT SIM PASS";
      else
         report "BOOT SIM FAIL";
      end if;
      finished <= true;
      wait for 1 us;
      if ok then finish(0); else finish(1); end if;
      wait;
   end process;

end architecture;
