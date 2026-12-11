-- zxn_ip_mem.vhd (next-k325t): inferred replacements for the six Xilinx IP memories the official
-- upstream core instantiates as components (synth-zxnext/zxnext-issue5/*.xcix, not used here).
-- Same entity and port names, same behaviour as the IP configuration noted at each instantiation:
--   sdpram_128_8, sdpram_16_9, sdpram_64_9, keyjoy_sdpram_64_6: simple dual port distributed RAM,
--     synchronous write on CLK, asynchronous read at DPRA
--   spram_320_9: single port distributed RAM, synchronous write, asynchronous read
--   sdpbram_16k_8: simple dual port block RAM, write port A (CLKA), read port B (CLKB, ENB) with the
--     data registered once on CLKB ("sync read zero delay": no extra output register)
-- keyjoy_sdpram_64_6 starts with the contents of the core's ram/init/keyjoy_64_6.coe (sinclair / cursor
-- key mappings).
--
-- Copyright (C) 2026 next-k325t contributors
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sdpram_128_8 is
   port (
      DPRA : in  std_logic_vector(6 downto 0) := (others => '0');
      CLK  : in  std_logic;
      WE   : in  std_logic;
      DPO  : out std_logic_vector(7 downto 0);
      A    : in  std_logic_vector(6 downto 0) := (others => '0');
      D    : in  std_logic_vector(7 downto 0) := (others => '0')
   );
end entity;

architecture rtl of sdpram_128_8 is
   type mem_t is array (0 to 127) of std_logic_vector(7 downto 0);
   signal mem : mem_t := (others => (others => '0'));
   attribute ram_style : string;
   attribute ram_style of mem : signal is "distributed";
begin
   process (CLK)
   begin
      if rising_edge(CLK) then
         if WE = '1' then
            mem(to_integer(unsigned(A))) <= D;
         end if;
      end if;
   end process;
   DPO <= mem(to_integer(unsigned(DPRA)));
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sdpram_16_9 is
   port (
      DPRA : in  std_logic_vector(3 downto 0) := (others => '0');
      CLK  : in  std_logic;
      WE   : in  std_logic;
      DPO  : out std_logic_vector(8 downto 0);
      A    : in  std_logic_vector(3 downto 0) := (others => '0');
      D    : in  std_logic_vector(8 downto 0) := (others => '0')
   );
end entity;

architecture rtl of sdpram_16_9 is
   type mem_t is array (0 to 15) of std_logic_vector(8 downto 0);
   signal mem : mem_t := (others => (others => '0'));
   attribute ram_style : string;
   attribute ram_style of mem : signal is "distributed";
begin
   process (CLK)
   begin
      if rising_edge(CLK) then
         if WE = '1' then
            mem(to_integer(unsigned(A))) <= D;
         end if;
      end if;
   end process;
   DPO <= mem(to_integer(unsigned(DPRA)));
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sdpram_64_9 is
   port (
      DPRA : in  std_logic_vector(5 downto 0) := (others => '0');
      CLK  : in  std_logic;
      WE   : in  std_logic;
      DPO  : out std_logic_vector(8 downto 0);
      A    : in  std_logic_vector(5 downto 0) := (others => '0');
      D    : in  std_logic_vector(8 downto 0) := (others => '0')
   );
end entity;

architecture rtl of sdpram_64_9 is
   type mem_t is array (0 to 63) of std_logic_vector(8 downto 0);
   signal mem : mem_t := (others => (others => '0'));
   attribute ram_style : string;
   attribute ram_style of mem : signal is "distributed";
begin
   process (CLK)
   begin
      if rising_edge(CLK) then
         if WE = '1' then
            mem(to_integer(unsigned(A))) <= D;
         end if;
      end if;
   end process;
   DPO <= mem(to_integer(unsigned(DPRA)));
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity keyjoy_sdpram_64_6 is
   port (
      DPRA : in  std_logic_vector(5 downto 0) := (others => '0');
      CLK  : in  std_logic;
      WE   : in  std_logic;
      DPO  : out std_logic_vector(5 downto 0);
      A    : in  std_logic_vector(5 downto 0) := (others => '0');
      D    : in  std_logic_vector(5 downto 0) := (others => '0')
   );
end entity;

architecture rtl of keyjoy_sdpram_64_6 is
   type mem_t is array (0 to 63) of std_logic_vector(5 downto 0);
   signal mem : mem_t := (
      "100011", "100100", "100010", "100001", "100000", "011001", "011000", "011010",
      "011011", "011100", "100010", "011100", "100100", "100011", "100000", "111111",
      "000111", "000111", "000111", "000111", "000111", "000111", "000111", "000111",
      "000111", "000111", "000111", "000111", "000111", "000111", "000111", "000111",
      "100011", "100100", "100010", "100001", "100000", "011001", "011000", "011010",
      "011011", "011100", "100010", "011100", "100100", "100011", "100000", "111111",
      "000111", "000111", "000111", "000111", "000111", "000111", "000111", "000111",
      "000111", "000111", "000111", "000111", "000111", "000111", "000111", "000111"
   );
   attribute ram_style : string;
   attribute ram_style of mem : signal is "distributed";
begin
   process (CLK)
   begin
      if rising_edge(CLK) then
         if WE = '1' then
            mem(to_integer(unsigned(A))) <= D;
         end if;
      end if;
   end process;
   DPO <= mem(to_integer(unsigned(DPRA)));
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity spram_320_9 is
   port (
      CLK : in  std_logic;
      WE  : in  std_logic;
      SPO : out std_logic_vector(8 downto 0);
      A   : in  std_logic_vector(8 downto 0) := (others => '0');
      D   : in  std_logic_vector(8 downto 0) := (others => '0')
   );
end entity;

architecture rtl of spram_320_9 is
   type mem_t is array (0 to 511) of std_logic_vector(8 downto 0);
   signal mem : mem_t := (others => (others => '0'));
   attribute ram_style : string;
   attribute ram_style of mem : signal is "distributed";
begin
   process (CLK)
   begin
      if rising_edge(CLK) then
         if WE = '1' then
            mem(to_integer(unsigned(A))) <= D;
         end if;
      end if;
   end process;
   SPO <= mem(to_integer(unsigned(A)));
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sdpbram_16k_8 is
   port (
      WEA   : in  std_logic_vector(0 downto 0);
      ADDRA : in  std_logic_vector(13 downto 0);
      DINA  : in  std_logic_vector(7 downto 0);
      CLKA  : in  std_logic;
      ENB   : in  std_logic;
      ADDRB : in  std_logic_vector(13 downto 0);
      DOUTB : out std_logic_vector(7 downto 0);
      CLKB  : in  std_logic
   );
end entity;

architecture rtl of sdpbram_16k_8 is
   type mem_t is array (0 to 16383) of std_logic_vector(7 downto 0);
   signal mem : mem_t := (others => (others => '0'));
   attribute ram_style : string;
   attribute ram_style of mem : signal is "block";
   signal q : std_logic_vector(7 downto 0) := (others => '0');
begin
   process (CLKA)
   begin
      if rising_edge(CLKA) then
         if WEA(0) = '1' then
            mem(to_integer(unsigned(ADDRA))) <= DINA;
         end if;
      end if;
   end process;
   process (CLKB)
   begin
      if rising_edge(CLKB) then
         if ENB = '1' then
            q <= mem(to_integer(unsigned(ADDRB)));
         end if;
      end if;
   end process;
   DOUTB <= q;
end architecture;
