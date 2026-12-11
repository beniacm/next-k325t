-- tb_dcblock.vhd: zxn_dcblock with TICK = 1.  Criteria: after 20000 samples of a constant 1664 (the
-- core's resting mix) the output is 0 +- 1 LSB; a square wave of +-256 around it (period 100 samples)
-- keeps its peak-to-peak (2048 +- 5 %) and has a mean of 0 +- 8.  Generic BYPASS = true: the official
-- path ('0' & x & "00") instead -- the control, which must fail the silence criterion.
-- Glitches: in the silence x drops to 0 for one clock in every tick phase position (the board's mix
-- has single-clock glitches); the output must stay 0 +- 1.  Generic NOMEDIAN = true (TICK = 1: one
-- sample per tick, no median possible) is the control for that criterion.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.env.all;
entity tb_dcblock is generic (BYPASS : boolean := false; NOMEDIAN : boolean := false; NOHOLD : boolean := false); end entity;
architecture sim of tb_dcblock is
   function tick_of(nm : boolean) return natural is begin if nm then return 1; else return 3; end if; end function;
   signal clk : std_logic := '0';
   signal x   : std_logic_vector(12 downto 0) := std_logic_vector(to_unsigned(1664, 13));
   signal yf  : std_logic_vector(15 downto 0);
   signal rst : std_logic := '0';
   signal hld : std_logic;
   signal y   : signed(15 downto 0);
begin
   clk <= not clk after 5 ns;
   dut : entity work.zxn_dcblock generic map (TICK => tick_of(NOMEDIAN), K => 10, MEDIAN => not NOMEDIAN) port map (clk => clk, x => x, hold => hld, y => yf);
   hld <= '0' when NOHOLD else rst;
   y <= signed('0' & x & "00") when BYPASS else signed(yf);
   process
      variable ok : boolean := true;
      variable mx, mn, sum : integer;
   begin
      for i in 1 to 60000 loop wait until rising_edge(clk); end loop;
      wait until rising_edge(clk);
      report "silence: " & integer'image(to_integer(y));
      if abs(to_integer(y)) > 1 then ok := false; end if;
      -- single-clock glitches to 0, one per 7 clocks (every phase of the tick in turn)
      mx := 0;
      for i in 0 to 20999 loop
         if i mod 7 = 3 then x <= (others => '0'); else x <= std_logic_vector(to_unsigned(1664, 13)); end if;
         wait until rising_edge(clk);
         if abs(to_integer(y)) > mx then mx := abs(to_integer(y)); end if;
      end loop;
      x <= std_logic_vector(to_unsigned(1664, 13));
      report "glitches: max |y| " & integer'image(mx);
      if mx > 1 then ok := false; end if;
      -- a machine reset: the mix is 0 for 400 clocks while reset is asserted (and the hold with it)
      mx := 0;
      for i in 0 to 5999 loop
         if i >= 1000 and i < 1400 then x <= (others => '0'); rst <= '1';
         else x <= std_logic_vector(to_unsigned(1664, 13)); rst <= '0'; end if;
         wait until rising_edge(clk);
         if abs(to_integer(y)) > mx then mx := abs(to_integer(y)); end if;
      end loop;
      report "reset pulse: max |y| " & integer'image(mx);
      if mx > 1 then ok := false; end if;
      mx := -100000; mn := 100000; sum := 0;
      for i in 0 to 29999 loop
         if (i / 150) mod 2 = 0 then x <= std_logic_vector(to_unsigned(1664 + 256, 13));
         else x <= std_logic_vector(to_unsigned(1664 - 256, 13)); end if;
         wait until rising_edge(clk);
         if i >= 15000 then
            if to_integer(y) > mx then mx := to_integer(y); end if;
            if to_integer(y) < mn then mn := to_integer(y); end if;
            sum := sum + to_integer(y);
         end if;
      end loop;
      report "beep: p-p " & integer'image(mx - mn) & " mean " & integer'image(sum / 15000);
      if abs((mx - mn) - 2048) > 102 or abs(sum / 15000) > 8 then ok := false; end if;
      if ok then report "DCBLOCK PASS"; else report "DCBLOCK FAIL"; end if;
      if ok then finish(0); else finish(1); end if;
   end process;
end architecture;
