-- zxn_dcblock.vhd (next-k325t): DC blocker for the HDMI audio of the Next-compatible core.
-- The core's audio mix (13 bits, unsigned) rests at a level that depends on the sound set-up (e.g.
-- 1664 with the DACs idle at their midpoints); the official top sends it to HDMI as signed PCM, i.e.
-- with a DC offset.  y[n] = x[n] - x[n-1] + (1 - 2^-K) y[n-1], evaluated every TICK clocks (the
-- corner is f_tick / (2 pi 2^K): 28 MHz / 512 / 6434 = 8.5 Hz with K = 10), out = y * 4 as 16-bit
-- signed PCM (the official scaling of the 13-bit mix), saturated.  Silence becomes 0.
-- hold = 1 (the machine in reset, and one tick after): the input sample is held, so the reset's zero
-- of the mix gives silence instead of a click.
-- MEDIAN = true: each tick uses the median of three samples taken TICK/3 clocks apart (immune to a
-- single-clock glitch of the input).  Default false: the board's spikes of 2026-12-09 (a021552e) were
-- under investigation as machine resets, not glitches (NOTES.md); the option stays for comparison.
-- Copyright (C) 2026 next-k325t contributors
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity zxn_dcblock is
   generic (
      TICK : natural := 512;
      MEDIAN : boolean := false;
      K    : natural := 10
   );
   port (
      clk  : in  std_logic;
      x    : in  std_logic_vector(12 downto 0);     -- unsigned
      hold : in  std_logic := '0';                   -- 1 = keep the last input sample (machine reset)
      y    : out std_logic_vector(15 downto 0)      -- signed PCM
   );
end entity;

architecture rtl of zxn_dcblock is
   signal cnt   : natural range 0 to TICK - 1 := 0;
   signal x_d   : signed(14 downto 0) := (others => '0');
   signal acc   : signed(31 downto 0) := (others => '0');   -- y * 2^K
   signal y_r   : signed(15 downto 0) := (others => '0');
   signal init  : std_logic := '1';
   signal s0, s1 : unsigned(12 downto 0) := (others => '0');
begin
   process (clk)
      variable xs, d : signed(14 downto 0);
      variable a     : signed(31 downto 0);
      variable o     : signed(31 downto 0);
      variable s2, m : unsigned(12 downto 0);
   begin
      if rising_edge(clk) then
         if cnt = TICK / 3 then
            s0 <= unsigned(x);
         end if;
         if cnt = 2 * TICK / 3 then
            s1 <= unsigned(x);
         end if;
         if cnt = TICK - 1 then
            cnt <= 0;
            s2 := unsigned(x);
            if not MEDIAN then
               m := s2;
            elsif (s0 <= s1 and s1 <= s2) or (s2 <= s1 and s1 <= s0) then
               m := s1;
            elsif (s1 <= s0 and s0 <= s2) or (s2 <= s0 and s0 <= s1) then
               m := s0;
            else
               m := s2;
            end if;
            xs := signed("00" & m);
            if hold = '1' then
               xs := x_d;                       -- a machine reset zeroes the mix: no step into the filter
            end if;
            if init = '1' then
               d := (others => '0');           -- first sample: no step from 0
               init <= '0';
            else
               d := xs - x_d;
            end if;
            x_d <= xs;
            a := acc + shift_left(resize(d, 32), K) - shift_right(acc, K);
            acc <= a;
            o := shift_left(shift_right(a, K), 2);
            if o > 32767 then
               y_r <= to_signed(32767, 16);
            elsif o < -32768 then
               y_r <= to_signed(-32768, 16);
            else
               y_r <= resize(o, 16);
            end if;
         else
            cnt <= cnt + 1;
         end if;
      end if;
   end process;
   y <= std_logic_vector(y_r);
end architecture;
