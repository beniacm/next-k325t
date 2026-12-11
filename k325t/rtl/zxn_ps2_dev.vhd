-- zxn_ps2_dev.vhd (next-k325t): a PS/2 keyboard on the device side of the line, for the core's own
-- PS/2 keyboard decoder (ps2_keyb / ps2_iobase).  The Linux module sends set-2 scancode bytes (with
-- their E0 / F0 prefixes); they wait in a 32-byte FIFO and go out as PS/2 frames (start 0, 8 data bits
-- LSB first, odd parity, stop 1), the device generating the clock at about 12.5 kHz: data changes in
-- the middle of the high phase, the host samples at the falling edge.
--
-- The line is the wired AND of this device and the host (ps2_keyb pulls clock / data low when its
-- outputs are 0).  The host holding the clock low inhibits: a frame in progress is abandoned and sent
-- again later.  Host-to-device transfers (ps2_keyb sends $F8 only after a $AA self-test byte, which
-- this device never sends) are not answered.
--
-- Copyright (C) 2026 next-k325t contributors
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity zxn_ps2_dev is
   generic (
      HALF_BIT : natural := 1120      -- clocks per half bit (28 MHz: 40 us)
   );
   port (
      clk        : in  std_logic;
      reset      : in  std_logic;
      in_valid   : in  std_logic;
      in_byte    : in  std_logic_vector(7 downto 0);
      in_full    : out std_logic;
      host_clk   : in  std_logic;     -- the host's clock output (0 = pulls low)
      host_data  : in  std_logic;     -- the host's data output (0 = pulls low)
      line_clk   : out std_logic;
      line_data  : out std_logic
   );
end entity;

architecture rtl of zxn_ps2_dev is
   type fifo_t is array (0 to 31) of std_logic_vector(7 downto 0);
   signal fifo     : fifo_t := (others => (others => '0'));
   signal wp, rp   : unsigned(4 downto 0) := (others => '0');
   signal count    : unsigned(5 downto 0) := (others => '0');
   signal dev_clk  : std_logic := '1';
   signal dev_data : std_logic := '1';
   signal sh       : std_logic_vector(10 downto 0) := (others => '1');
   signal bitn     : unsigned(3 downto 0) := (others => '0');
   signal timer    : unsigned(15 downto 0) := (others => '0');
   type state_t is (S_IDLE, S_SETUP, S_LOW, S_HIGH, S_GAP);
   signal state    : state_t := S_IDLE;
   signal hclk_s   : std_logic_vector(1 downto 0) := "11";
   signal pop      : std_logic;
begin
   line_clk  <= dev_clk and host_clk;
   line_data <= dev_data and host_data;
   in_full   <= '1' when count >= 30 else '0';

   pop <= '1' when state = S_GAP and timer = 0 and bitn = 11 else '0';

   process (clk)
   begin
      if rising_edge(clk) then
         if reset = '1' then
            wp <= (others => '0'); rp <= (others => '0'); count <= (others => '0');
         else
            if in_valid = '1' and count < 32 then
               fifo(to_integer(wp)) <= in_byte;
               wp <= wp + 1;
            end if;
            if pop = '1' then
               rp <= rp + 1;
            end if;
            if in_valid = '1' and count < 32 and pop = '0' then
               count <= count + 1;
            elsif (in_valid = '0' or count = 32) and pop = '1' then
               count <= count - 1;
            end if;
         end if;
      end if;
   end process;

   process (clk)
      variable b : std_logic_vector(7 downto 0);
   begin
      if rising_edge(clk) then
         hclk_s <= hclk_s(0) & host_clk;
         if reset = '1' then
            state <= S_IDLE; dev_clk <= '1'; dev_data <= '1'; timer <= (others => '0'); bitn <= (others => '0');
         elsif hclk_s(1) = '0' and state /= S_IDLE then
            -- host inhibit: abandon the frame (the byte stays in the FIFO), release the line
            state <= S_IDLE; dev_clk <= '1'; dev_data <= '1'; timer <= to_unsigned(4 * HALF_BIT, 16);
         else
            if timer /= 0 then
               timer <= timer - 1;
            end if;
            case state is
               when S_IDLE =>
                  dev_clk <= '1'; dev_data <= '1';
                  if timer = 0 and count /= 0 and hclk_s(1) = '1' then
                     b := fifo(to_integer(rp));
                     sh <= '1' & not (b(0) xor b(1) xor b(2) xor b(3) xor b(4) xor b(5) xor b(6) xor b(7)) & b & '0';
                     bitn <= (others => '0');
                     timer <= to_unsigned(HALF_BIT / 2, 16);
                     state <= S_SETUP;
                  end if;
               when S_SETUP =>                         -- clock high, data set
                  dev_data <= sh(0);
                  if timer = 0 then
                     dev_clk <= '0'; timer <= to_unsigned(HALF_BIT, 16); state <= S_LOW;
                  end if;
               when S_LOW =>
                  if timer = 0 then
                     dev_clk <= '1'; timer <= to_unsigned(HALF_BIT / 2, 16);
                     sh <= '1' & sh(10 downto 1);
                     bitn <= bitn + 1;
                     if bitn = 10 then
                        state <= S_GAP; timer <= to_unsigned(2 * HALF_BIT, 16);
                     else
                        state <= S_HIGH;
                     end if;
                  end if;
               when S_HIGH =>
                  if timer = 0 then
                     timer <= to_unsigned(HALF_BIT / 2, 16); state <= S_SETUP;
                  end if;
               when S_GAP =>                           -- stop bit sent: line idle, then the next byte
                  dev_data <= '1';
                  if timer = 0 then
                     state <= S_IDLE;
                  end if;
            end case;
         end if;
      end if;
   end process;
end architecture;
