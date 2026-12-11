-- zxn_system.vhd (next-k325t): the machine of the upstream issue 5 (KS3) top level
-- without the board's pins, clock generators and HDMI encoder, for the QMTech XC7K325T board with a
-- Linux module.  Simulated as a whole (sim/boot); zxnext_k325t_top.vhd adds the board parts.
--
-- Derived from zxnext_top_issue5.vhd of the ZX Spectrum Next project's FPGA core 3.02.04
-- (https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA, branch 30204, commit dc8d764),
-- Copyright 2025 Alvin Albrecht and Fabio Belavenuto, GPL-3.0-or-later.  Kept as in that file: the
-- reset state machine, clock enables, button debouncing, PS/2 keyboard, function keys, membrane
-- scanner, membrane joystick mapping, SRAM port arbitration and timing, the SD card SPI registers, and
-- the zxnext instance with its generics.  Changed (next-k325t, 2026-12-05):
--   * SRAM pins -> zxn_ram (block RAM, RAM_KB bytes); same one-cycle request / latch timing
--   * SD card pins -> sd_emu (SPI-mode SDHC emulator, served by the Linux module) on SD0; SD1 empty
--   * SPI flash -> not connected (reads $FF): the board's configuration flash holds other cores
--   * PS/2 keyboard pins -> zxn_ps2_dev (scancode bytes from the module)
--   * PS/2 mouse -> mouse movement packets from the module, accumulated as ps2_mouse.v does
--   * joystick connectors -> joystick states from the module (no MD pad protocol)
--   * membrane keyboard, expansion bus, ESP, Pi GPIO, I2C devices, tape: none (inputs idle)
--   * VGA output removed; HDMI parts (hdmi_frame, encoder) are in the board top
--   * external reset input (module / button / clock lock) = power-on reset
--   * machine id (nextreg 0x00) 0x1A instead of the original machine's 0x0A (2026-12-11)
--
-- Copyright (C) 2026 next-k325t contributors
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.std_logic_unsigned.all;

entity zxn_system is
   generic (
      g_machine_id      : unsigned(7 downto 0)   := X"1A";   -- nextreg 0x00: this board (the original machine: 0x0A)
      g_video_def       : unsigned(2 downto 0)   := "000";
      g_version         : unsigned(7 downto 0)   := X"32";   -- 3.02
      g_sub_version     : unsigned(7 downto 0)   := X"04";   -- .04
      g_board_issue     : unsigned(3 downto 0)   := X"3";    -- issue 5 (KS3), nextreg 0x0F
      g_option          : unsigned(15 downto 0)  := X"FFF2"; -- as the official issue 5 build
      RAM_KB            : natural := 1024
   );
   port (
      CLK_28            : in  std_logic;
      CLK_28_n          : in  std_logic;
      CLK_14            : in  std_logic;
      CLK_7             : in  std_logic;
      CLK_CPU           : in  std_logic;
      CLK_SD            : in  std_logic;     -- SD emulator, >= 8 x the SPI clock (140 MHz)

      rst_in            : in  std_logic;     -- power-on reset request (any clock, level)

      -- cpu clock selection (for the board's clock muxes)
      cpu_speed         : out std_logic_vector(1 downto 0);
      cpu_contend       : out std_logic;
      cpu_clk_lsb       : out std_logic;

      -- core reload requests
      reset_hard_req    : out std_logic;     -- F1 / nextreg 0x02 hard reset (one CLK_28 cycle)
      flashboot_req     : out std_logic;     -- nextreg 0x10 core load (one CLK_28 cycle)
      flashboot_coreid  : out std_logic_vector(4 downto 0);
      reset_hard_active : out std_logic;
      reset_active      : out std_logic;

      -- buttons (1 = pressed; any clock)
      btn_reset         : in  std_logic;
      btn_multiface     : in  std_logic;
      btn_drive         : in  std_logic;

      -- PS/2 set-2 scancode bytes (CLK_28)
      kbd_valid         : in  std_logic;
      kbd_byte          : in  std_logic_vector(7 downto 0);
      kbd_full          : out std_logic;

      -- mouse packet (CLK_28): buttons b0 left, b1 right, b2 middle; dx, dy (PS/2 sense: up > 0), dz
      mse_valid         : in  std_logic;
      mse_buttons       : in  std_logic_vector(2 downto 0);
      mse_dx            : in  std_logic_vector(7 downto 0);
      mse_dy            : in  std_logic_vector(7 downto 0);
      mse_dz            : in  std_logic_vector(3 downto 0);

      -- joysticks (levels, active high: MODE X Z Y START A C B U D L R)
      joy_left          : in  std_logic_vector(11 downto 0);
      joy_right         : in  std_logic_vector(11 downto 0);

      -- SD card emulator, server side (CLK_SD)
      sd_rd_req         : out std_logic;
      sd_wr_req         : out std_logic;
      sd_lba            : out unsigned(31 downto 0);
      sd_seq            : out unsigned(7 downto 0);
      sd_rd_ready       : in  std_logic;
      sd_rd_error       : in  std_logic;
      sd_wr_ack         : in  std_logic;
      sd_wr_nak         : in  std_logic;
      sd_rbuf_addr      : out unsigned(8 downto 0);
      sd_rbuf_data      : in  std_logic_vector(7 downto 0);
      sd_wbuf_we        : out std_logic;
      sd_wbuf_addr      : out unsigned(8 downto 0);
      sd_wbuf_data      : out std_logic_vector(7 downto 0);
      sd_inited         : out std_logic;
      sd_cmd_count      : out unsigned(7 downto 0);
      sd_last_cmd       : out unsigned(7 downto 0);

      -- ESP UART (CLK_28)
      uart0_rx          : in  std_logic := '1';
      uart0_tx          : out std_logic;

      -- video to the HDMI framer (zxn_rgb etc. change with CLK_14 / the pixel enable)
      rgb               : out std_logic_vector(8 downto 0);
      rgb_vs_n          : out std_logic;
      rgb_hs_n          : out std_logic;
      rgb_blank_n       : out std_logic;
      video_50_60       : out std_logic;
      video_scanlines   : out std_logic_vector(1 downto 0);
      video_mode        : out std_logic_vector(2 downto 0);
      machine_timing    : out std_logic_vector(2 downto 0);
      hdmi_reset        : out std_logic;
      hdmi_pixel_en     : out std_logic;
      hdmi_lock         : out std_logic;

      -- audio (CLK_28)
      audio_L           : out std_logic_vector(12 downto 0);
      audio_R           : out std_logic_vector(12 downto 0);
      hdmi_audio_en     : out std_logic;

      -- Xilinx peripherals (DNA_PORT / XADC in the board top)
      xdna_load         : out std_logic;
      xdna_shift        : out std_logic;
      xdna_do           : in  std_logic := '0';
      xadc_reset        : out std_logic;
      xadc_den          : out std_logic;
      xadc_daddr        : out std_logic_vector(6 downto 0);
      xadc_dwe          : out std_logic;
      xadc_drdy         : in  std_logic := '0';
      xadc_di           : out std_logic_vector(15 downto 0);
      xadc_do           : in  std_logic_vector(15 downto 0) := (others => '0');
      xadc_busy         : in  std_logic := '0';
      xadc_eoc          : in  std_logic := '0';
      xadc_eos          : in  std_logic := '0';
      xadc_convst       : out std_logic
   );
end entity;

architecture rtl of zxn_system is

   -- input synchronisation
   signal rst_in_s               : std_logic_vector(2 downto 0) := (others => '1');
   signal btn_s                  : std_logic_vector(5 downto 0) := (others => '0');

   -- resets
   signal poweron_counter        : std_logic_vector(4 downto 0) := (others => '1');
   signal reset_poweron          : std_logic;
   signal actual_video_mode      : std_logic_vector(2 downto 0) := (others => '0');
   signal video_timing_change    : std_logic;
   type reset_state_t is (S_RESET_IDLE, S_RESET_HARD_0, S_RESET_HARD_1, S_RESET_SOFT_0, S_RESET_SOFT_1);
   signal reset_state            : reset_state_t := S_RESET_HARD_0;
   signal reset_state_next       : reset_state_t;
   signal reset_counter          : std_logic_vector(9 downto 0) := (others => '1');
   signal reset_counter_start    : std_logic;
   signal reset_counter_en       : std_logic;
   signal reset_counter_eb       : std_logic;
   signal reset_counter_done     : std_logic;
   signal reset_hard             : std_logic;
   signal reset_soft             : std_logic;
   signal reset                  : std_logic;

   -- clock enables
   signal clk_28_div             : std_logic_vector(17 downto 0) := (others => '0');
   signal clkdiv_3_0, clkdiv_6_4, clkdiv_8_7, clkdiv_17_9 : std_logic;
   signal CLK_28_PSG_EN          : std_logic := '0';
   signal CLK_28_DEBOUNCE_EN     : std_logic := '0';
   signal CLK_28_MEMBRANE_EN     : std_logic := '0';
   signal CLK_28_PS2_218KHZ      : std_logic;

   -- buttons
   signal btn_reset_noise_n, btn_reset_db_n : std_logic;
   signal btn_m1_multiface_noise_n, btn_m1_multiface_db_n, btn_m1_multiface_n : std_logic;
   signal btn_drive_divmmc_noise_n, btn_drive_divmmc_db_n, btn_drive_divmmc_n : std_logic;

   -- keyboard
   signal m_reset                : std_logic_vector(1 downto 0) := "01";
   signal ps2_kbd_clock_out, ps2_kbd_data_out : std_logic;
   signal ps2_line_clk, ps2_line_data : std_logic;
   signal ps2_line_clk_q, ps2_line_data_q : std_logic := '1';
   signal ps2_kbd_col            : std_logic_vector(6 downto 0);
   signal ps2_mf_nmi_n, ps2_divmmc_nmi_n : std_logic;
   signal ps2_function_keys_n    : std_logic_vector(8 downto 1);
   signal membrane_index         : std_logic_vector(2 downto 0);
   signal membrane_rows          : std_logic_vector(7 downto 0);
   signal membrane_col           : std_logic_vector(4 downto 0);
   signal membrane_stick_col     : std_logic_vector(6 downto 0);
   signal keyb_col               : std_logic_vector(6 downto 0);
   signal key_row_filtered       : std_logic_vector(7 downto 0);
   signal membrane_function_keys : std_logic_vector(10 downto 1);
   signal extended_function_keys : std_logic_vector(4 downto 0);

   -- mouse
   signal mouse_x, mouse_y, mouse_z : std_logic_vector(7 downto 0) := (others => '0');
   signal mouse_button           : std_logic_vector(2 downto 0) := (others => '0');
   signal xydx, xydy             : std_logic_vector(7 downto 0);

   -- core
   signal zxn_cpu_speed          : std_logic_vector(1 downto 0);
   signal zxn_reset_soft, zxn_reset_hard, zxn_reset_peripheral : std_logic;
   signal zxn_flashboot          : std_logic;
   signal zxn_coreid             : std_logic_vector(4 downto 0);
   signal zxn_function_keys      : std_logic_vector(10 downto 1);
   signal zxn_buttons            : std_logic_vector(1 downto 0);
   signal zxn_cancel_extended_entries : std_logic;
   signal zxn_key_row            : std_logic_vector(7 downto 0);
   signal zxn_key_col            : std_logic_vector(4 downto 0);
   signal zxn_extended_keys      : std_logic_vector(15 downto 0);
   signal zxn_keymap_addr        : std_logic_vector(8 downto 0);
   signal zxn_keymap_dat         : std_logic_vector(7 downto 0);
   signal zxn_keymap_we, zxn_joymap_we : std_logic;
   signal zxn_joy_io_mode_en, zxn_joy_io_mode_pin_7 : std_logic;
   signal zxn_joy_left_type, zxn_joy_right_type : std_logic_vector(2 downto 0);
   signal zxn_ps2_mode           : std_logic;
   signal zxn_mouse_control      : std_logic_vector(2 downto 0);
   signal zxn_i2c_scl_n_o, zxn_i2c_sda_n_o : std_logic;
   signal i2c_scl_q, i2c_sda_q   : std_logic := '1';
   signal zxn_spi_ss_flash_n, zxn_spi_ss_sd1_n, zxn_spi_ss_sd0_n : std_logic;
   signal zxn_spi_sck, zxn_spi_mosi : std_logic;
   signal zxn_uart0_rtr          : std_logic;
   signal zxn_video_mode         : std_logic_vector(2 downto 0);
   signal zxn_bus_en, zxn_bus_clken : std_logic;

   -- sram
   signal zxn_ram_a_addr         : std_logic_vector(21 downto 0);
   signal zxn_ram_a_req, zxn_ram_a_rd_n : std_logic;
   signal zxn_ram_a_do           : std_logic_vector(7 downto 0);
   signal zxn_ram_a_di           : std_logic_vector(7 downto 0);
   signal zxn_ram_b_addr         : std_logic_vector(20 downto 0);
   signal zxn_ram_b_req_t        : std_logic;
   signal zxn_ram_b_di           : std_logic_vector(7 downto 0);
   signal zxn_ram_c_addr         : std_logic_vector(20 downto 0);
   signal zxn_ram_c_req, zxn_ram_c_rd_n : std_logic;
   signal zxn_ram_c_do, zxn_ram_c_di : std_logic_vector(7 downto 0);
   signal zxn_ram_c_ack          : std_logic;
   signal zxn_ram_b_req          : std_logic;
   signal sram_port_b_req        : std_logic := '0';
   signal zxn_ram_b_grant, zxn_ram_c_grant : std_logic;
   signal port_a_active, port_b_active, port_c_active : std_logic := '0';
   signal port_a_rd, port_c_rd   : std_logic := '0';
   signal sram_port_a_dat, sram_port_b_dat, sram_port_c_dat : std_logic_vector(7 downto 0) := (others => '0');
   signal ram_q1, ram_q2         : std_logic_vector(7 downto 0);
   signal ram_en1, ram_we1, ram_en2, ram_we2 : std_logic;
   signal ram_addr2              : std_logic_vector(21 downto 0);

   -- sd card
   signal sd_sclk_q, sd_mosi_q   : std_logic := '0';
   signal sd_emu_miso            : std_logic;
   signal sd_miso_q              : std_logic;

begin

   ------------------------------------------------------------
   -- INPUT SYNCHRONISATION -----------------------------------
   ------------------------------------------------------------

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         rst_in_s <= rst_in_s(1 downto 0) & rst_in;
         btn_s <= btn_s(2 downto 0) & btn_drive & btn_multiface & btn_reset;
      end if;
   end process;

   ------------------------------------------------------------
   -- RESETS (official top; rst_in restarts the power-on reset)
   ------------------------------------------------------------

   video_timing_change <= '1' when zxn_video_mode /= actual_video_mode else '0';

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         if video_timing_change = '1' or rst_in_s(2) = '1' then
            actual_video_mode <= zxn_video_mode;
            poweron_counter <= (others => '1');
         elsif reset_poweron = '1' then
            poweron_counter <= poweron_counter - 1;
         end if;
      end if;
   end process;

   reset_poweron <= '1' when poweron_counter /= "00000" else '0';

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         reset_state <= reset_state_next;
      end if;
   end process;

   process (reset_poweron, reset_state, zxn_reset_soft, reset_counter_done)
   begin
      if reset_poweron = '1' then
         reset_state_next <= S_RESET_HARD_0;
      else
         case reset_state is
            when S_RESET_IDLE =>
               if zxn_reset_soft = '1' then
                  reset_state_next <= S_RESET_SOFT_0;
               else
                  reset_state_next <= S_RESET_IDLE;
               end if;
            when S_RESET_HARD_0 =>
               reset_state_next <= S_RESET_HARD_1;
            when S_RESET_HARD_1 =>
               if reset_counter_done = '1' then
                  reset_state_next <= S_RESET_IDLE;
               else
                  reset_state_next <= S_RESET_HARD_1;
               end if;
            when S_RESET_SOFT_0 =>
               reset_state_next <= S_RESET_SOFT_1;
            when S_RESET_SOFT_1 =>
               if reset_counter_done = '1' then
                  reset_state_next <= S_RESET_IDLE;
               else
                  reset_state_next <= S_RESET_SOFT_1;
               end if;
            when others =>
               reset_state_next <= S_RESET_IDLE;
         end case;
      end if;
   end process;

   reset_counter_start <= '1' when reset_state = S_RESET_HARD_0 or reset_state = S_RESET_SOFT_0 else '0';
   reset_counter_en <= '1';   -- no expansion bus reset line to wait for
   reset_hard <= '1' when reset_state = S_RESET_HARD_0 or reset_state = S_RESET_HARD_1 else '0';
   reset_soft <= '1' when reset_state = S_RESET_SOFT_0 or reset_state = S_RESET_SOFT_1 else '0';
   reset <= reset_hard or reset_soft;

   reset_hard_active <= reset_hard;
   reset_active <= reset;

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         if reset_counter_start = '1' then
            reset_counter <= (others => '1');
         elsif reset_counter_eb = '1' or (reset_counter_en = '1' and reset_counter(0) = '1') then
            reset_counter <= reset_counter - 1;
         end if;
      end if;
   end process;

   reset_counter_eb <= '1' when reset_counter(9 downto 1) /= "000000000" else '0';
   reset_counter_done <= '1' when reset_counter_eb = '0' and reset_counter(0) = '0' else '0';

   reset_hard_req <= zxn_reset_hard;
   flashboot_req <= zxn_flashboot;
   flashboot_coreid <= zxn_coreid;

   ------------------------------------------------------------
   -- CLOCK ENABLES (official top) ----------------------------
   ------------------------------------------------------------

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         clk_28_div <= clk_28_div + 1;
      end if;
   end process;

   CLK_28_PS2_218KHZ <= clk_28_div(6);

   clkdiv_3_0 <= '1' when clk_28_div(3 downto 0) = "1111" else '0';
   clkdiv_6_4 <= '1' when clk_28_div(6 downto 4) = "111" else '0';
   clkdiv_8_7 <= '1' when clk_28_div(8 downto 7) = "11" else '0';
   clkdiv_17_9 <= '1' when clk_28_div(17 downto 9) = "111111111" else '0';

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         CLK_28_PSG_EN <= clkdiv_3_0;
         CLK_28_DEBOUNCE_EN <= clkdiv_17_9 and clkdiv_8_7 and clkdiv_6_4 and clkdiv_3_0;
         CLK_28_MEMBRANE_EN <= clkdiv_8_7 and clkdiv_6_4 and clkdiv_3_0;
      end if;
   end process;

   ------------------------------------------------------------
   -- SRAM (block RAM) ----------------------------------------
   ------------------------------------------------------------

   -- Port A (cpu / dma) has the first RAM port to itself; ports B (layer 2) and C (pi) share the
   -- second, B first.  Request taken at the rising edge, read data latched at the next one, as the
   -- official top; no RAM cycles while the machine is in reset.

   zxn_ram_b_req <= zxn_ram_b_req_t xor sram_port_b_req;
   zxn_ram_b_grant <= zxn_ram_b_req;
   zxn_ram_c_grant <= zxn_ram_c_req and not zxn_ram_b_req;

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         if zxn_ram_b_grant = '1' then
            sram_port_b_req <= zxn_ram_b_req_t;
         end if;
      end if;
   end process;

   ram_en1 <= zxn_ram_a_req and not reset;
   ram_we1 <= zxn_ram_a_rd_n;
   ram_en2 <= (zxn_ram_b_grant or zxn_ram_c_grant) and not reset;
   ram_we2 <= zxn_ram_c_grant and zxn_ram_c_rd_n;
   ram_addr2 <= '0' & zxn_ram_b_addr when zxn_ram_b_grant = '1' else '0' & zxn_ram_c_addr;

   ram_i : entity work.zxn_ram
   generic map (RAM_KB => RAM_KB)
   port map (
      clk   => CLK_28,
      en1   => ram_en1,
      we1   => ram_we1,
      addr1 => zxn_ram_a_addr,
      d1    => zxn_ram_a_do,
      q1    => ram_q1,
      en2   => ram_en2,
      we2   => ram_we2,
      addr2 => ram_addr2,
      d2    => zxn_ram_c_do,
      q2    => ram_q2
   );

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         if reset = '1' then
            port_a_active <= '0'; port_b_active <= '0'; port_c_active <= '0';
            port_a_rd <= '0'; port_c_rd <= '0';
         else
            port_a_active <= zxn_ram_a_req;
            port_a_rd <= not zxn_ram_a_rd_n;
            port_b_active <= zxn_ram_b_grant;
            port_c_active <= zxn_ram_c_grant;
            port_c_rd <= not zxn_ram_c_rd_n;
         end if;
         if port_a_active = '1' and port_a_rd = '1' then
            sram_port_a_dat <= ram_q1;
         end if;
         if port_b_active = '1' then
            sram_port_b_dat <= ram_q2;
         end if;
         if port_c_active = '1' and port_c_rd = '1' then
            sram_port_c_dat <= ram_q2;
         end if;
      end if;
   end process;

   zxn_ram_a_di <= sram_port_a_dat;
   zxn_ram_b_di <= sram_port_b_dat;
   zxn_ram_c_di <= sram_port_c_dat;
   zxn_ram_c_ack <= port_c_active;

   ------------------------------------------------------------
   -- BUTTONS (official debouncing; inputs from the module) ---
   ------------------------------------------------------------

   db_0_noise : entity work.debounce
   generic map (INITIAL_STATE => '1', COUNTER_SIZE => 4)
   port map (clk_i => CLK_28, clk_en_i => '1', button_i => not btn_s(3), button_o => btn_reset_noise_n);

   db_0_bounce : entity work.debounce
   generic map (INITIAL_STATE => '1', COUNTER_SIZE => 3)
   port map (clk_i => CLK_28, clk_en_i => CLK_28_DEBOUNCE_EN, button_i => btn_reset_noise_n, button_o => btn_reset_db_n);

   db_1_noise : entity work.debounce
   generic map (INITIAL_STATE => '1', COUNTER_SIZE => 4)
   port map (clk_i => CLK_28, clk_en_i => '1', button_i => not btn_s(4), button_o => btn_m1_multiface_noise_n);

   db_1_bounce : entity work.debounce
   generic map (INITIAL_STATE => '1', COUNTER_SIZE => 3)
   port map (clk_i => CLK_28, clk_en_i => CLK_28_DEBOUNCE_EN, button_i => btn_m1_multiface_noise_n, button_o => btn_m1_multiface_db_n);

   btn_m1_multiface_n <= btn_m1_multiface_db_n and ps2_mf_nmi_n;

   db_2_noise : entity work.debounce
   generic map (INITIAL_STATE => '1', COUNTER_SIZE => 4)
   port map (clk_i => CLK_28, clk_en_i => '1', button_i => not btn_s(5), button_o => btn_drive_divmmc_noise_n);

   db_2_bounce : entity work.debounce
   generic map (INITIAL_STATE => '1', COUNTER_SIZE => 3)
   port map (clk_i => CLK_28, clk_en_i => CLK_28_DEBOUNCE_EN, button_i => btn_drive_divmmc_noise_n, button_o => btn_drive_divmmc_db_n);

   btn_drive_divmmc_n <= btn_drive_divmmc_db_n and ps2_divmmc_nmi_n;

   ------------------------------------------------------------
   -- MOUSE (packets from the module, accumulated as ps2_mouse.v)
   ------------------------------------------------------------

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         if reset_poweron = '1' then
            m_reset <= "01";
         else
            case m_reset is
               when "01"   => if clk_28_div(7) = '0' then m_reset <= "11"; end if;
               when "11"   => if clk_28_div(7) = '1' then m_reset <= "00"; end if;
               when others => m_reset <= "00";
            end case;
         end if;
      end if;
   end process;

   -- ps2_mouse.v: dpi 00 = delta * 2, 01 = delta, 10 = delta / 2, 11 = delta / 4 (arithmetic)
   with zxn_mouse_control(1 downto 0) select xydx <=
      mse_dx(6 downto 0) & '0'                         when "00",
      mse_dx                                           when "01",
      mse_dx(7) & mse_dx(7 downto 1)                   when "10",
      mse_dx(7) & mse_dx(7) & mse_dx(7 downto 2)       when others;

   with zxn_mouse_control(1 downto 0) select xydy <=
      mse_dy(6 downto 0) & '0'                         when "00",
      mse_dy                                           when "01",
      mse_dy(7) & mse_dy(7 downto 1)                   when "10",
      mse_dy(7) & mse_dy(7) & mse_dy(7 downto 2)       when others;

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         if m_reset(0) = '1' then
            mouse_x <= (others => '0'); mouse_y <= (others => '0'); mouse_z <= (others => '0');
            mouse_button <= (others => '0');
         elsif mse_valid = '1' then
            mouse_x <= mouse_x + xydx;
            mouse_y <= mouse_y + xydy;
            mouse_z <= mouse_z + (mse_dz(3) & mse_dz(3) & mse_dz(3) & mse_dz(3) & mse_dz);
            if zxn_mouse_control(2) = '1' then
               mouse_button <= mse_buttons(2) & mse_buttons(0) & mse_buttons(1);   -- M, R, L swapped
            else
               mouse_button <= mse_buttons(2) & mse_buttons(1) & mse_buttons(0);
            end if;
         end if;
      end if;
   end process;

   ------------------------------------------------------------
   -- KEYBOARD (PS/2 from the module, official decoder) -------
   ------------------------------------------------------------

   ps2_dev : entity work.zxn_ps2_dev
   port map (
      clk       => CLK_28,
      reset     => reset_poweron,
      in_valid  => kbd_valid,
      in_byte   => kbd_byte,
      in_full   => kbd_full,
      host_clk  => ps2_kbd_clock_out,
      host_data => ps2_kbd_data_out,
      line_clk  => ps2_line_clk,
      line_data => ps2_line_data
   );

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         ps2_line_clk_q <= ps2_line_clk;
         ps2_line_data_q <= ps2_line_data;
      end if;
   end process;

   ps2_kbd_mod : entity work.ps2_keyb
   generic map (CLK_KHZ => 218)
   port map (
      i_CLK             => CLK_28,
      i_CLK_n           => CLK_28_n,
      i_CLK_PS2         => CLK_28_PS2_218KHZ,
      i_reset           => m_reset(0),
      i_ps2_clk_in      => ps2_line_clk_q,
      i_ps2_data_in     => ps2_line_data_q,
      o_ps2_clk_out_en  => open,
      o_ps2_clk_out     => ps2_kbd_clock_out,
      o_ps2_data_out_en => open,
      o_ps2_data_out    => ps2_kbd_data_out,
      i_membrane_row    => membrane_index,
      o_membrane_col    => ps2_kbd_col,
      o_mf_nmi_n        => ps2_mf_nmi_n,
      o_divmmc_nmi_n    => ps2_divmmc_nmi_n,
      o_ps2_func_keys_n => ps2_function_keys_n,
      i_keymap_addr     => zxn_keymap_addr,
      i_keymap_data     => zxn_keymap_dat,
      i_keymap_we       => zxn_keymap_we
   );

   emu_fnkeys_mod : entity work.emu_fnkeys
   generic map (
      CLOCK_EN_PERIOD_MS   => 10,
      BUTTON_PERIOD_MS     => 1000,
      ENABLE_FN_EXT        => g_option(12)
   )
   port map (
      i_CLK             => CLK_28,
      i_CLK_EN          => CLK_28_DEBOUNCE_EN,
      i_reset           => reset_poweron,
      i_rows            => zxn_key_row,
      o_rows_filtered   => key_row_filtered,
      i_cols            => membrane_col,
      o_cols_filtered   => zxn_key_col,
      i_button_m1_n     => btn_m1_multiface_n,
      i_button_reset_n  => btn_reset_db_n,
      o_fnkeys          => membrane_function_keys,
      o_fnkeys_ext      => extended_function_keys
   );

   membrane_mod : entity work.membrane
   port map (
      i_CLK             => CLK_28,
      i_CLK_EN          => CLK_28_MEMBRANE_EN,
      i_reset           => reset_poweron,
      i_rows            => key_row_filtered,
      o_cols            => membrane_col,
      o_membrane_rows   => membrane_rows,
      o_membrane_ridx   => membrane_index,
      i_membrane_cols   => keyb_col,
      i_cancel_extended_entries => zxn_cancel_extended_entries,
      o_extended_keys   => zxn_extended_keys
   );

   -- no physical membrane: its columns read all ones
   keyb_col <= membrane_stick_col and ps2_kbd_col;

   membrane_stick_mod : entity work.membrane_stick
   port map (
      i_CLK             => CLK_28,
      i_CLK_EN          => CLK_28_MEMBRANE_EN,
      i_reset           => reset,
      i_joy_en_n        => zxn_joy_io_mode_en,
      i_joy_left        => joy_left,
      i_joy_left_type   => zxn_joy_left_type,
      i_joy_right       => joy_right,
      i_joy_right_type  => zxn_joy_right_type,
      i_membrane_row    => membrane_index,
      o_membrane_col    => membrane_stick_col,
      i_keymap_addr     => zxn_keymap_addr(4 downto 0),
      i_keymap_data     => zxn_keymap_dat(5 downto 0),
      i_keymap_we       => zxn_joymap_we
   );

   ------------------------------------------------------------
   -- SD CARD (emulated card on SD0, SD1 empty, no SPI flash) -
   ------------------------------------------------------------

   -- sck / mosi registered on the cpu clock as the official top does at its pins
   process (CLK_CPU)
   begin
      if rising_edge(CLK_CPU) then
         if zxn_spi_ss_flash_n = '1' then
            sd_sclk_q <= zxn_spi_sck;
            sd_mosi_q <= zxn_spi_mosi;
         end if;
      end if;
   end process;

   sdemu : entity work.sd_emu
   generic map (SYNC_IN => true, MISO_ON_FALL => true, CS_GATE => true, MULTI_READ => true, REGISTERS => true)
   port map (
      clk       => CLK_SD,
      sd_cs_n   => zxn_spi_ss_sd0_n,
      sd_sclk   => sd_sclk_q,
      sd_mosi   => sd_mosi_q,
      sd_miso   => sd_emu_miso,
      rd_req    => sd_rd_req,
      wr_req    => sd_wr_req,
      req_lba   => sd_lba,
      req_seq   => sd_seq,
      rd_ready  => sd_rd_ready,
      rd_error  => sd_rd_error,
      wr_ack    => sd_wr_ack,
      wr_nak    => sd_wr_nak,
      abort     => reset_hard,
      rbuf_addr => sd_rbuf_addr,
      rbuf_data => sd_rbuf_data,
      wbuf_we   => sd_wbuf_we,
      wbuf_addr => sd_wbuf_addr,
      wbuf_data => sd_wbuf_data,
      inited    => sd_inited,
      cmd_count => sd_cmd_count,
      last_cmd  => sd_last_cmd
   );

   sd_miso_q <= sd_emu_miso when zxn_spi_ss_sd0_n = '0' else '1';

   ------------------------------------------------------------
   -- CORE ----------------------------------------------------
   ------------------------------------------------------------

   zxn_function_keys <= (membrane_function_keys(10) or not btn_drive_divmmc_n) & membrane_function_keys(9) & (membrane_function_keys(8 downto 1) or not ps2_function_keys_n(8 downto 1));
   zxn_buttons <= (not btn_drive_divmmc_n) & (not btn_m1_multiface_n);

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         i2c_scl_q <= zxn_i2c_scl_n_o;
         i2c_sda_q <= zxn_i2c_sda_n_o;
      end if;
   end process;

   cpu_speed <= zxn_cpu_speed;
   video_mode <= zxn_video_mode;

   zxnext : entity work.zxnext
   generic map (
      g_machine_id         => g_machine_id,
      g_video_def          => g_video_def,
      g_version            => g_version,
      g_sub_version        => g_sub_version,
      g_board_issue        => g_board_issue,
      g_video_inc          => "11",
      g_option             => g_option
   )
   port map (
      i_CLK_28             => CLK_28,
      i_CLK_28_n           => CLK_28_n,
      i_CLK_14             => CLK_14,
      i_CLK_7              => CLK_7,
      i_CLK_CPU            => CLK_CPU,
      i_CLK_PSG_EN         => CLK_28_PSG_EN,

      o_CPU_SPEED          => zxn_cpu_speed,
      o_CPU_CONTEND        => cpu_contend,
      o_CPU_CLK_LSB        => cpu_clk_lsb,

      i_RESET              => reset,

      o_RESET_SOFT         => zxn_reset_soft,
      o_RESET_HARD         => zxn_reset_hard,
      o_RESET_PERIPHERAL   => zxn_reset_peripheral,

      o_FLASH_BOOT         => zxn_flashboot,
      o_CORE_ID            => zxn_coreid,

      i_SPKEY_FUNCTION     => zxn_function_keys,
      i_SPKEY_BUTTONS      => zxn_buttons,
      i_SPKEY_FUNCTION_EXT => extended_function_keys,

      o_KBD_CANCEL         => zxn_cancel_extended_entries,
      o_KBD_ROW            => zxn_key_row,
      i_KBD_COL            => zxn_key_col,
      i_KBD_EXTENDED_KEYS  => zxn_extended_keys,

      o_KEYMAP_ADDR        => zxn_keymap_addr,
      o_KEYMAP_DATA        => zxn_keymap_dat,
      o_KEYMAP_WE          => zxn_keymap_we,
      o_JOYMAP_WE          => zxn_joymap_we,

      i_JOY_LEFT           => joy_left,
      i_JOY_RIGHT          => joy_right,

      o_JOY_IO_MODE_EN     => zxn_joy_io_mode_en,
      o_JOY_IO_MODE_PIN_7  => zxn_joy_io_mode_pin_7,
      o_JOY_LEFT_TYPE      => zxn_joy_left_type,
      o_JOY_RIGHT_TYPE     => zxn_joy_right_type,

      i_MOUSE_X            => mouse_x,
      i_MOUSE_Y            => mouse_y,
      i_MOUSE_BUTTON       => mouse_button,
      i_MOUSE_WHEEL        => mouse_z(3 downto 0),

      o_PS2_MODE           => zxn_ps2_mode,
      o_MOUSE_CONTROL      => zxn_mouse_control,

      -- I2C: no device on the bus; the lines read what the core drives (pull-ups)
      i_I2C_SCL_n          => i2c_scl_q,
      i_I2C_SDA_n          => i2c_sda_q,
      o_I2C_SCL_n          => zxn_i2c_scl_n_o,
      o_I2C_SDA_n          => zxn_i2c_sda_n_o,

      o_SPI_SS_FLASH_n     => zxn_spi_ss_flash_n,
      o_SPI_SS_SD1_n       => zxn_spi_ss_sd1_n,
      o_SPI_SS_SD0_n       => zxn_spi_ss_sd0_n,
      o_SPI_SCK            => zxn_spi_sck,
      o_SPI_MOSI           => zxn_spi_mosi,
      i_SPI_SD_MISO        => sd_miso_q,
      i_SPI_FLASH_MISO     => '1',

      i_UART0_RX           => uart0_rx,
      o_UART0_TX           => uart0_tx,
      i_UART0_CTS_n        => '0',
      o_UART0_RTR_n        => zxn_uart0_rtr,

      o_RGB                => rgb,
      o_RGB_VS_n           => rgb_vs_n,
      o_RGB_HS_n           => rgb_hs_n,
      o_RGB_BK_n           => rgb_blank_n,

      o_VIDEO_50_60        => video_50_60,
      o_VIDEO_SCANLINES    => video_scanlines,
      o_VIDEO_SCANDOUBLE   => open,
      o_VIDEO_MODE         => zxn_video_mode,
      o_MACHINE_TIMING     => machine_timing,

      o_HDMI_RESET         => hdmi_reset,
      o_HDMI_PIXEL         => hdmi_pixel_en,
      o_HDMI_LOCK          => hdmi_lock,

      o_AUDIO_HDMI_AUDIO_EN => hdmi_audio_en,
      o_AUDIO_SPEAKER_EN   => open,
      o_AUDIO_SPEAKER_EXCL => open,
      i_AUDIO_EAR          => '0',
      o_AUDIO_PI_FE_EAR     => open,
      o_AUDIO_ISSUE2_FE_MIC => open,
      o_AUDIO_MIC          => open,
      o_AUDIO_EAR          => open,
      o_AUDIO_L            => audio_L,
      o_AUDIO_R            => audio_R,

      o_RAM_A_ADDR_21      => zxn_ram_a_addr(21),
      o_RAM_A_ADDR         => zxn_ram_a_addr(20 downto 0),
      o_RAM_A_REQ          => zxn_ram_a_req,
      o_RAM_A_RD_n         => zxn_ram_a_rd_n,
      i_RAM_A_DI           => zxn_ram_a_di,
      o_RAM_A_DO           => zxn_ram_a_do,

      o_RAM_B_ADDR         => zxn_ram_b_addr,
      o_RAM_B_REQ_T        => zxn_ram_b_req_t,
      i_RAM_B_DI           => zxn_ram_b_di,

      o_RAM_C_ADDR         => zxn_ram_c_addr,
      o_RAM_C_REQ          => zxn_ram_c_req,
      o_RAM_C_RD_n         => zxn_ram_c_rd_n,
      i_RAM_C_DI           => zxn_ram_c_di,
      o_RAM_C_DO           => zxn_ram_c_do,
      i_RAM_C_ACK          => zxn_ram_c_ack,

      o_BUS_ADDR           => open,
      i_BUS_DI             => (others => '1'),
      o_BUS_DO             => open,
      o_BUS_MREQ_n         => open,
      o_BUS_IORQ_n         => open,
      o_BUS_RD_n           => open,
      o_BUS_WR_n           => open,
      o_BUS_M1_n           => open,
      i_BUS_WAIT_n         => '1',
      i_BUS_NMI_n          => '1',
      i_BUS_INT_n          => '1',
      o_BUS_INT_n          => open,
      i_BUS_BUSREQ_n       => '1',
      o_BUS_BUSAK_n        => open,
      o_BUS_HALT_n         => open,
      o_BUS_RFSH_n         => open,
      o_BUS_IEO            => open,
      i_BUS_ROMCS_n        => '1',
      i_BUS_IORQULA_n      => '1',
      o_BUS_P3_MTR_n       => open,
      o_BUS_P3_DRD_n       => open,
      o_BUS_P3_DWR_n       => open,
      o_BUS_EN             => zxn_bus_en,
      o_BUS_CLKEN          => zxn_bus_clken,
      o_BUS_NMI_DEBOUNCE_DISABLE => open,

      i_ESP_GPIO_20        => "111",
      o_ESP_GPIO_0         => open,
      o_ESP_GPIO_0_EN      => open,

      -- Pi GPIO inputs held high (a floating Pi UART RX input picks up noise)
      i_GPIO               => (others => '1'),
      o_GPIO               => open,
      o_GPIO_EN            => open,

      o_XDNA_LOAD          => xdna_load,
      o_XDNA_SHIFT         => xdna_shift,
      i_XDNA_DO            => xdna_do,

      o_XADC_RESET         => xadc_reset,
      o_XADC_DEN           => xadc_den,
      o_XADC_DADDR         => xadc_daddr,
      o_XADC_DWE           => xadc_dwe,
      i_XADC_DRDY          => xadc_drdy,
      o_XADC_DI            => xadc_di,
      i_XADC_DO            => xadc_do,
      i_XADC_BUSY          => xadc_busy,
      i_XADC_EOC           => xadc_eoc,
      i_XADC_EOS           => xadc_eos,
      o_XADC_CONVST        => xadc_convst,
      o_XADC_CONTROL       => open
   );

end architecture;
