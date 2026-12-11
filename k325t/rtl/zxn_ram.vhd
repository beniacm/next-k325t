-- zxn_ram.vhd (next-k325t): the machine's external SRAM as block RAM.
--
-- The official issue 5 top (zxnext_top_issue5.vhd, "SRAM INTERFACE") runs one SRAM cycle per 28 MHz
-- period: the request (address, rd_n, write data) is taken at a rising edge of CLK_28 and a read's
-- byte is latched at the next rising edge.  A block RAM does the same: it takes the address at edge k,
-- its output is valid after edge k and the arbiter (zxn_system) latches it at edge k+1.
--
-- Two ports (the SRAM has one): port 1 = port A (CPU / DMA, read / write), port 2 = ports B (Layer 2,
-- read) and C (Pi SPI slave, read / write), arbitrated in zxn_system.  RAM_KB bytes from address 0;
-- addresses at or above RAM_KB * 1024 read $FF and ignore writes (as an unfitted SRAM chip on a 1 MB
-- KS1 board reads open bus).
--
-- Copyright (C) 2026 next-k325t contributors
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity zxn_ram is
   generic (
      RAM_KB : natural := 1024        -- power of two, 64 .. 2048
   );
   port (
      clk   : in  std_logic;
      en1   : in  std_logic;
      we1   : in  std_logic;
      addr1 : in  std_logic_vector(21 downto 0);
      d1    : in  std_logic_vector(7 downto 0);
      q1    : out std_logic_vector(7 downto 0);
      en2   : in  std_logic;
      we2   : in  std_logic;
      addr2 : in  std_logic_vector(21 downto 0);
      d2    : in  std_logic_vector(7 downto 0);
      q2    : out std_logic_vector(7 downto 0)
   );
end entity;

architecture rtl of zxn_ram is
   function log2(n : natural) return natural is
      variable r : natural := 0;
   begin
      while 2 ** r < n loop r := r + 1; end loop;
      return r;
   end function;
   constant AW : natural := log2(RAM_KB * 1024);
   type mem_t is array (0 to RAM_KB * 1024 - 1) of std_logic_vector(7 downto 0);
   shared variable mem : mem_t;
   attribute ram_style : string;
   attribute ram_style of mem : variable is "block";
   signal r1, r2     : std_logic_vector(7 downto 0) := (others => '0');
   signal in1, in2   : std_logic := '0';
   signal hi1, hi2   : std_logic;
begin
   hi1 <= '1' when unsigned(addr1(21 downto AW)) /= 0 else '0';
   hi2 <= '1' when unsigned(addr2(21 downto AW)) /= 0 else '0';

   process (clk)
   begin
      if rising_edge(clk) then
         if en1 = '1' then
            if we1 = '1' and hi1 = '0' then
               mem(to_integer(unsigned(addr1(AW-1 downto 0)))) := d1;
            end if;
            r1 <= mem(to_integer(unsigned(addr1(AW-1 downto 0))));
            in1 <= not hi1;
         end if;
      end if;
   end process;

   process (clk)
   begin
      if rising_edge(clk) then
         if en2 = '1' then
            if we2 = '1' and hi2 = '0' then
               mem(to_integer(unsigned(addr2(AW-1 downto 0)))) := d2;
            end if;
            r2 <= mem(to_integer(unsigned(addr2(AW-1 downto 0))));
            in2 <= not hi2;
         end if;
      end if;
   end process;

   q1 <= r1 when in1 = '1' else x"FF";
   q2 <= r2 when in2 = '1' else x"FF";
end architecture;
