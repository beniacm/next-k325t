
-- VGA Test Pattern Generator
-- Copyright 2025 Alvin Albrecht
--
-- This file is part of the ZX Spectrum Next Project
-- <https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA/tree/master/cores>
--
-- The ZX Spectrum Next FPGA source code is free software: you can 
-- redistribute it and/or modify it under the terms of the GNU General 
-- Public License as published by the Free Software Foundation, either 
-- version 3 of the License, or (at your option) any later version.
--
-- The ZX Spectrum Next FPGA source code is distributed in the hope 
-- that it will be useful, but WITHOUT ANY WARRANTY; without even the 
-- implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR 
-- PURPOSE.  See the GNU General Public License for more details.
--
-- You should have received a copy of the GNU General Public License
-- along with the ZX Spectrum Next FPGA source code.  If not, see 
-- <https://www.gnu.org/licenses/>.

-- Display 9-bit, 12-bit and 24-bit colour patterns to test VGA circuit

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.std_logic_unsigned.all;

entity video_test_pattern is
port
(
   i_CLK                : in std_logic;
   i_CLK_x2             : in std_logic;

   i_vsync_n            : in std_logic;
   i_hsync_n            : in std_logic;

   o_r                  : out std_logic_vector(7 downto 0);
   o_g                  : out std_logic_vector(7 downto 0);
   o_b                  : out std_logic_vector(7 downto 0)
);
end entity;

architecture rtl of video_test_pattern is

   signal vsync_n_d             : std_logic_vector(1 downto 0) := "11";
   signal hsync_n_d             : std_logic_vector(1 downto 0) := "11";
   
   signal vsync_re              : std_logic;
   signal hsync_re              : std_logic;

   type   v_state_t             is (VS_RESET, VS_BLANK_0, VS_RAINBOW, VS_BLANK_1, VS_RG, VS_BLANK_2, VS_BGR);
   signal v_state               : v_state_t := VS_RESET;
   signal v_next_state          : v_state_t;
   
   signal vcount                : std_logic_vector(6 downto 0) := (others => '0');
   signal vcount_next           : std_logic_vector(6 downto 0);
   
   type   h_state_t             is (HS_RESET, HS_BLANK, HS_GENERATE);
   signal h_state               : h_state_t := HS_RESET;
   signal h_next_state          : h_state_t;

   signal hcount                : std_logic_vector(9 downto 0) := (others => '0');
   signal hcount_next           : std_logic_vector(9 downto 0);
   
   signal rainbow_delta         : std_logic_vector(16 downto 0) := (others => '0');
   
   signal r8                    : std_logic_vector(7 downto 0);
   signal g8                    : std_logic_vector(7 downto 0);
   signal b8                    : std_logic_vector(7 downto 0);
   
   signal r8_r                  : std_logic_vector(7 downto 0) := (others => '0');
   signal g8_r                  : std_logic_vector(7 downto 0) := (others => '0');
   signal b8_r                  : std_logic_vector(7 downto 0) := (others => '0');

begin

   -- edge detection

   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         vsync_n_d <= vsync_n_d(0) & i_vsync_n;
         hsync_n_d <= hsync_n_d(0) & i_hsync_n;
      end if;
   end process;
   
   vsync_re <= vsync_n_d(0) and not vsync_n_d(1);
   hsync_re <= hsync_n_d(0) and not hsync_n_d(1);

   -- vertical pixel tracker
   
   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         v_state <= v_next_state;
      end if;
   end process;
   
   process (v_state, vcount_next)
   begin
      if vsync_re = '1' then
         v_next_state <= VS_BLANK_0;
      else
         case v_state is
      
            when VS_RESET   =>
               v_next_state <= VS_RESET;
         
            when VS_BLANK_0 =>
               if vcount_next(5 downto 4) = "11" then
                  v_next_state <= VS_RAINBOW;
               else
                  v_next_state <= VS_BLANK_0;
               end if;
         
            when VS_RAINBOW =>
               if vcount_next(6) = '1' then
                  v_next_state <= VS_BLANK_1;
               else
                  v_next_state <= VS_RAINBOW;
               end if;
         
            when VS_BLANK_1 =>
               if vcount_next(4) = '1' then
                  v_next_state <= VS_RG;
               else
                  v_next_state <= VS_BLANK_1;
               end if;
         
            when VS_RG      =>
               if vcount_next(6) = '1' then
                  v_next_state <= VS_BLANK_2;
               else
                  v_next_state <= VS_RG;
               end if;
            
            when VS_BLANK_2 =>
               if vcount_next(4) = '1' then
                  v_next_state <= VS_BGR;
               else
                  v_next_state <= VS_BLANK_2;
               end if;
            
            when VS_BGR     =>
               if vcount_next(6) = '1' then
                  v_next_state <= VS_RESET;
               else
                  v_next_state <= VS_BGR;
               end if;
         
            when others     =>
               v_next_state <= VS_RESET;
            
         end case;
      end if;
   end process;
   
   vcount_next <= (vcount + 1) when hsync_re = '1' else (vcount);
   
   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         if v_next_state /= v_state then
            vcount <= (others => '0');
         else
            vcount <= vcount_next;
         end if;
      end if;
   end process;
   
   -- horizontal pixel tracker
   
   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         h_state <= h_next_state;
      end if;
   end process;

   process (h_state, hcount_next)
   begin
      if hsync_re = '1' then
         h_next_state <= HS_BLANK;
      else
         case h_state is

            when HS_RESET =>
               h_next_state <= HS_RESET;
         
            when HS_BLANK =>
               if hcount_next(7 downto 6) = "11" then
                  h_next_state <= HS_GENERATE;
               else
                  h_next_state <= HS_BLANK;
               end if;
         
            when HS_GENERATE =>
               if hcount_next(9) = '1' then
                  h_next_state <= HS_RESET;
               else
                  h_next_state <= HS_GENERATE;
               end if;

            when others =>
               h_next_state <= HS_RESET;

         end case;
      end if;
   end process;
   
   hcount_next <= hcount + 1;
   
   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         if h_next_state /= h_state then
            hcount <= (others => '0');
         else
            hcount <= hcount_next;
         end if;
      end if;
   end process;

   -- generate pattern

   process (i_CLK)
   begin
      if rising_edge(i_CLK) then
         if (v_state /= VS_RAINBOW) or (h_state /= HS_GENERATE) then
            rainbow_delta <= (others => '0');
         else
            rainbow_delta <= rainbow_delta + x"FF";
         end if;
      end if;
   end process;

   process (h_state, v_state, rainbow_delta, hcount)
   begin
      if h_state /= HS_GENERATE then
         r8 <= (others => '0');
         g8 <= (others => '0');
         b8 <= (others => '0');
      else
         case v_state is
         
            when VS_RAINBOW =>
            
               r8 <= not rainbow_delta(16 downto 9);
               if rainbow_delta(16) = '0' then
                  g8 <= rainbow_delta(15 downto 8);
               else
                  g8 <= not rainbow_delta(15 downto 8);
               end if;
               b8 <= rainbow_delta(16 downto 9);
            
            when VS_RG =>
            
               if hcount(8) = '0' then
                  r8 <= hcount(7 downto 0);
                  g8 <= (others => '0');
               else
                  r8 <= (others => '0');
                  g8 <= hcount(7 downto 0);
               end if;
               b8 <= (others => '0');
            
            when VS_BGR =>
            
               if hcount(8) = '0' then
                  r8 <= (others => '0');
                  g8 <= (others => '0');
                  b8 <= hcount(7 downto 0);
               else
                  r8 <= hcount(7 downto 0);
                  g8 <= hcount(7 downto 0);
                  b8 <= hcount(7 downto 0);
               end if;
            
            when others =>
               r8 <= (others => '0');
               g8 <= (others => '0');
               b8 <= (others => '0');

         end case;
      end if;
   end process;
   
   process (i_CLK_x2)
   begin
      if falling_edge(i_CLK_x2) then
         if vcount(5) = '1' then
            r8_r <= r8;
            g8_r <= g8;
            b8_r <= b8;
         elsif vcount(4) = '1' then
            r8_r <= r8(7 downto 4) & x"0";
            g8_r <= g8(7 downto 4) & x"0";
            b8_r <= b8(7 downto 4) & x"0";
         else
            r8_r <= r8(7 downto 5) & '0' & x"0";
            g8_r <= g8(7 downto 5) & '0' & x"0";
            b8_r <= b8(7 downto 5) & '0' & x"0";
         end if;
      end if;
   end process;
   
   o_r <= r8_r;
   o_g <= g8_r;
   o_b <= b8_r;

end architecture;
