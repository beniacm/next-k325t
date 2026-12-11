-- zxnext_k325t_top.vhd (next-k325t): the Next-compatible core (upstream core 3.02.04, issue 5 / KS3
-- configuration) on the QMTech XC7K325T core board with a Radxa CM3 module (CM4 carrier).
--
--   zxn_system (the machine: core, block RAM, SD card emulator, keyboard / mouse / joystick inputs)
--   + clocks: one MMCM from the 50 MHz oscillator (VCO 700 MHz): CLK_28 /25, CLK_14 /50, CLK_7 /100,
--     CLK_SD 140 MHz /5, CLK_7A /100 phase-advanced (below, CLKOUT1B; CLK_14 on CLKOUT4); the cpu clock tree (contended 3.5 MHz
--     register, BUFGMUX_1 x 3) and the HDMI
--     clock generator (hdmi_plle2) as in the official issue 5 top; a second MMCM makes the bridge
--     clock (50 x 13 / 4 = 162.5 MHz)
--   + HDMI: the official hdmi_frame and hdmi encoder, serialised by hdmi_out_k325t on J11 (Sipeed DVI
--     Pmod; the green and clock pairs are swapped on the board: inverted)
--   + the Linux module's SPI bridge (rk_bridge, core id 6), the CORE_PUT mailbox, IPROG (ICAPE2)
--   + DNA_PORT and XADC for the core's nextregs, as the official top
--
-- The clock / video / HDMI parts follow zxnext_top_issue5.vhd of the ZX Spectrum Next project's core
-- 3.02.04 (https://gitlab.com/SpectrumNext/ZX_Spectrum_Next_FPGA, branch 30204, commit dc8d764),
-- Copyright 2025 Alvin Albrecht and Fabio Belavenuto, GPL-3.0-or-later.  Differences: the system
-- clock is a fixed 28 MHz (the official MMCM is reprogrammed for the VGA modes 1-6; this board has
-- HDMI only, which the official top produces in VGA modes 0 and 1 at 28 MHz); no VGA / RGB output,
-- no audio DACs, no expansion bus, ESP, Pi or joystick connectors.
--
-- Copyright (C) 2026 next-k325t contributors
-- SPDX-License-Identifier: GPL-3.0-or-later
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library UNISIM;
use UNISIM.VComponents.all;

entity zxnext_k325t_top is
   generic (
      g_board_issue    : unsigned(3 downto 0)  := X"3";      -- 3 = issue 5 (KS3), 2 = issue 4 (KS2)
      g_machine_id     : unsigned(7 downto 0)  := X"1A";     -- nextreg 0x00: this board (the original machine: 0x0A)
      RAM_KB           : natural := 1024;
      -- F1 / nextreg 0x02 hard reset: the official board reloads the core from flash.  false = restart
      -- this core's power-on reset instead (JTAG loads); true = IPROG to HARD_RESET_ADDR
      HARD_RESET_IPROG : boolean := false;
      HARD_RESET_ADDR  : std_logic_vector(31 downto 0) := X"00000000";
      -- 1 = the card emulator's read / write requests go to the module (normal); 0 = they never
      -- leave the FPGA (the card answers commands, reads stay unanswered, nothing is written): for
      -- a first load while the module's m65io does not know core 6 and would serve it the MEGA65's
      -- card whole
      SD_SERVICE       : natural := 1;
      -- 1 = bring-up aid: the left 96 pixels of every HDMI line are drawn as colour bars over the
      -- machine's picture (a picture that is never all black, in the machine's own HDMI raster)
      -- 2 = capture test pattern over the whole active area, in the machine's own raster: left half
      -- (x < 360) single-pixel vertical lines (white on even x, black on odd x), right half single-line
      -- horizontal stripes (white on even active lines, black on odd); survives only a 1:1 capture
      HDMI_TEST        : natural := 0;
      -- The contended 3.5 MHz cpu clock is a fabric register (CLK_3M5_CONT, official top) whose output
      -- reaches the BUFGMUX cascade about 2 ns (slow corner) after CLK_7 reaches it on its dedicated
      -- route, so in 3.5 MHz mode the cpu flip-flops clock late against CLK_28 / 14 / 7 (hold races,
      -- NOTES.md "Boot reliability").  true: the register is clocked by CLK_7A, a copy of CLK_7 from a
      -- spare MMCM output advanced by CPU3M5_ADV_DEG (-4.05 deg = 1.607 ns), so its edge leaves the
      -- first BUFGMUX about when CLK_7's does; same register, same logic, same whole-cycle phase.
      -- An MMCM output divided by 100 can be shifted by at most 229.95 deg, so CLK_7A is the
      -- complementary output CLKOUT1B of CLKOUT1 at 180 + CPU3M5_ADV_DEG = 175.95 deg (CLK_14 moves to
      -- CLKOUT4).  The register stays on the RISING edge: with a falling-edge register (tried) the
      -- generated clock c3m5 lost its source latency and got its edges half a cycle off in the tools.
      -- -4.05 deg balances the remaining difference between the corners (checked on the routed
      -- falling-edge variant: worst hold into the cpu -0.52 ns, out of it -0.71 ns before the router's fixing).
      -- false: the register on CLK_7 (official).
      CPU3M5_ADV       : boolean := true;
      CPU3M5_ADV_DEG   : real := -4.05
   );
   port (
      clk_in       : in  std_logic;                       -- 50 MHz
      reset_button : in  std_logic;                       -- SW3, low = pressed
      led          : out std_logic_vector(2 downto 0);
      tmds_data_p  : out std_logic_vector(2 downto 0);
      tmds_data_n  : out std_logic_vector(2 downto 0);
      tmds_clk_p   : out std_logic;
      tmds_clk_n   : out std_logic;
      rk_sck       : in  std_logic;
      rk_cs_n      : in  std_logic;
      rk_mosi      : in  std_logic;
      rk_miso      : out std_logic
   );
end entity;

architecture rtl of zxnext_k325t_top is

   signal CLK_50, clk_fb, clk_fb_b, c28_u, c28n_u, c14_u, c7_u, c140_u, c7a_u, CLK_7A : std_logic;
   signal CLK_28, CLK_28_n, CLK_14, CLK_7, CLK_SD : std_logic;
   signal locked, locked_br, clk_fb2, clk_fb2_b, cbr_u, clkbr : std_logic;

   signal CLK_3M5_CONT, CLK_i0, CLK_i1, CLK_CPU : std_logic;
   signal zxn_cpu_speed          : std_logic_vector(1 downto 0);
   signal zxn_clock_contend, zxn_clock_lsb : std_logic;

   signal CLK_HDMI, CLK_HDMIx5, CLK_HDMIx5_n : std_logic;
   signal clk_hdmi_valid         : std_logic;
   signal reset_hdmi             : std_logic;
   signal clk_28_rdy_n           : std_logic;

   signal zxn_rgb                : std_logic_vector(8 downto 0);
   signal zxn_rgb_vs_n, zxn_rgb_hs_n, zxn_rgb_blank_n : std_logic;
   signal zxn_video_50_60        : std_logic;
   signal zxn_video_scanlines    : std_logic_vector(1 downto 0);
   signal zxn_video_mode         : std_logic_vector(2 downto 0);
   signal zxn_machine_timing     : std_logic_vector(2 downto 0);
   signal zxn_hdmi_reset, zxn_hdmi_pixel_en, zxn_hdmi_lock, zxn_hdmi_audio : std_logic;
   signal zxn_audio_L, zxn_audio_R : std_logic_vector(12 downto 0);
   signal pcm_L, pcm_R           : std_logic_vector(15 downto 0);
   signal dcbo_L, dcbo_R          : std_logic_vector(15 downto 0);
   signal mb_diag                : std_logic_vector(7 downto 0);
   signal diag_bypass            : std_logic_vector(1 downto 0) := "00";
   signal aud_hold               : std_logic := '0';
   signal aud_hcnt               : unsigned(9 downto 0) := (others => '0');
   function b2sl (b : boolean) return std_logic is
   begin
      if b then return '1'; else return '0'; end if;
   end function;
   constant ADV_BIT              : std_logic := b2sl(CPU3M5_ADV);
   -- reset diagnosis (STATUS 72..83, 16-bit saturating counters, cleared only by configuration)
   subtype cnt16_t is unsigned(15 downto 0);
   signal n_lock, n_ctrl0, n_sw, n_hard, n_reset, n_zero : cnt16_t := (others => '0');
   signal lock50_d               : std_logic := '0';
   signal ctrl0_s                : std_logic_vector(2 downto 0) := "000";
   signal sw_d, hard_d2, ract_d  : std_logic := '0';

   signal hdmi_min_hactive, hdmi_min_hsync, hdmi_max_hsync, hdmi_max_hc : unsigned(9 downto 0);
   signal hdmi_min_vactive, hdmi_min_vsync, hdmi_max_vsync, hdmi_max_vc : unsigned(9 downto 0);
   signal toHDMI_rgb             : std_logic_vector(8 downto 0);
   signal toHDMI_hsync, toHDMI_vsync, toHDMI_blank : std_logic;
   signal tdms_r, tdms_g, tdms_b : std_logic_vector(9 downto 0);
   signal hdmi_rgb               : std_logic_vector(8 downto 0);
   signal tst_x                  : unsigned(9 downto 0) := (others => '0');
   signal tst_hs_d               : std_logic := '1';
   signal tst_vs_d               : std_logic := '1';
   signal tst_y                  : unsigned(9 downto 0) := (others => '0');
   signal tst_line_act           : std_logic := '0';
   signal hdmi_p, hdmi_n         : std_logic_vector(3 downto 0);

   -- bridge
   signal ctrl                   : std_logic_vector(7 downto 0);
   signal sd_rd_req, sd_wr_req, sd_rd_ready, sd_rd_error, sd_wr_ack, sd_wr_nak, sd_inited, sd_wbuf_we : std_logic;
   signal sd_lba                 : unsigned(31 downto 0);
   signal sd_seq, sd_cmd_count, sd_last_cmd : unsigned(7 downto 0);
   signal sd_rbuf_addr, sd_wbuf_addr : unsigned(8 downto 0);
   signal sd_rbuf_data, sd_wbuf_data : std_logic_vector(7 downto 0);
   signal mb_we, mb_push         : std_logic;
   signal mb_waddr, mb_len       : std_logic_vector(10 downto 0);
   signal mb_wdata, mb_frames, mb_dropped : std_logic_vector(7 downto 0);
   signal mb_free                : std_logic_vector(3 downto 0);
   signal kbd_valid, kbd_full, mse_valid : std_logic;
   signal kbd_byte, mse_dx, mse_dy : std_logic_vector(7 downto 0);
   signal mse_buttons            : std_logic_vector(2 downto 0);
   signal mse_dz                 : std_logic_vector(3 downto 0);
   signal joy_left, joy_right    : std_logic_vector(11 downto 0);
   signal br_iprog_toggle, iprog_toggle, bridge_active : std_logic;
   signal br_iprog_addr, iprog_addr : std_logic_vector(31 downto 0);
   signal core_iprog             : std_logic := '0';
   signal video_sel              : std_logic_vector(7 downto 0);
   signal br_rd_req, br_wr_req   : std_logic;

   -- resets
   signal sw_s                   : std_logic_vector(1 downto 0) := "00";
   signal sw_db                  : std_logic := '0';                      -- SW3 debounced (1 = pressed)
   signal sw_cnt                 : unsigned(15 downto 0) := (others => '0');
   signal rst_in                 : std_logic;
   signal hard_req, hard_req_d   : std_logic := '0';
   signal hard_stretch           : unsigned(7 downto 0) := (others => '0');
   signal reset_hard_active, reset_active : std_logic;

   -- status
   signal vsync_count            : unsigned(15 downto 0) := (others => '0');
   signal vs_d                   : std_logic := '1';
   signal flags                  : std_logic_vector(7 downto 0);

   -- xilinx peripherals
   signal xdna_load, xdna_shift, xdna_do : std_logic;
   signal xdna_out               : std_logic_vector(7 downto 0) := (others => '0');
   signal xadc_reset, xadc_den, xadc_dwe, xadc_drdy, xadc_busy, xadc_eoc, xadc_eos, xadc_convst : std_logic;
   signal xadc_daddr             : std_logic_vector(6 downto 0);
   signal xadc_di, xadc_do       : std_logic_vector(15 downto 0);

   signal heartbeat              : unsigned(24 downto 0) := (others => '0');

begin

   ------------------------------------------------------------
   -- CLOCKS --------------------------------------------------
   ------------------------------------------------------------

   bufg_50 : BUFG port map (I => clk_in, O => CLK_50);

   mmcm_sys : MMCME2_BASE
   generic map (
      BANDWIDTH => "OPTIMIZED", CLKIN1_PERIOD => 20.0, DIVCLK_DIVIDE => 1, CLKFBOUT_MULT_F => 14.0,
      CLKOUT0_DIVIDE_F => 25.0, CLKOUT1_DIVIDE => 100, CLKOUT1_PHASE => 180.0 + CPU3M5_ADV_DEG,
      CLKOUT2_DIVIDE => 100, CLKOUT3_DIVIDE => 5, CLKOUT4_DIVIDE => 50
   )
   port map (
      CLKIN1 => CLK_50, CLKFBIN => clk_fb_b, CLKFBOUT => clk_fb, CLKFBOUTB => open,
      CLKOUT0 => c28_u, CLKOUT0B => c28n_u, CLKOUT1 => open, CLKOUT1B => c7a_u,
      CLKOUT2 => c7_u, CLKOUT2B => open, CLKOUT3 => c140_u, CLKOUT3B => open,
      CLKOUT4 => c14_u, CLKOUT5 => open, CLKOUT6 => open,
      LOCKED => locked, PWRDWN => '0', RST => '0'
   );

   bufg_fb  : BUFG port map (I => clk_fb, O => clk_fb_b);
   bufg_28  : BUFG port map (I => c28_u,  O => CLK_28);
   bufg_28n : BUFG port map (I => c28n_u, O => CLK_28_n);
   bufg_14  : BUFG port map (I => c14_u,  O => CLK_14);
   bufg_7   : BUFG port map (I => c7_u,   O => CLK_7);
   bufg_140 : BUFG port map (I => c140_u, O => CLK_SD);
   gen_7a : if CPU3M5_ADV generate
      bufg_7a : BUFG port map (I => c7a_u, O => CLK_7A);
   end generate;
   gen_no7a : if not CPU3M5_ADV generate
      CLK_7A <= CLK_7;
   end generate;

   clk_28_rdy_n <= not locked;

   mmcm_br : MMCME2_BASE
   generic map (
      BANDWIDTH => "OPTIMIZED", CLKIN1_PERIOD => 20.0, DIVCLK_DIVIDE => 1, CLKFBOUT_MULT_F => 13.0,
      CLKOUT0_DIVIDE_F => 4.0
   )
   port map (
      CLKIN1 => CLK_50, CLKFBIN => clk_fb2_b, CLKFBOUT => clk_fb2, CLKFBOUTB => open,
      CLKOUT0 => cbr_u, CLKOUT0B => open, CLKOUT1 => open, CLKOUT1B => open, CLKOUT2 => open,
      CLKOUT2B => open, CLKOUT3 => open, CLKOUT3B => open, CLKOUT4 => open, CLKOUT5 => open,
      CLKOUT6 => open, LOCKED => locked_br, PWRDWN => '0', RST => '0'
   );

   bufg_fb2 : BUFG port map (I => clk_fb2, O => clk_fb2_b);
   bufg_br  : BUFG port map (I => cbr_u, O => clkbr);

   -- cpu clock selection (official top; the register on CLK_7A, see CPU3M5_ADV)

   process (CLK_7A)
   begin
      if rising_edge(CLK_7A) then
         if zxn_clock_lsb = '1' and zxn_clock_contend = '0' then
            CLK_3M5_CONT <= '0';
         elsif zxn_clock_lsb = '0' then
            CLK_3M5_CONT <= '1';
         end if;
      end if;
   end process;

   BUFGMUX1_i0 : BUFGMUX_1 port map (I0 => CLK_3M5_CONT, I1 => CLK_7, S => zxn_cpu_speed(0), O => CLK_i0);
   BUFGMUX1_i1 : BUFGMUX_1 port map (I0 => CLK_14, I1 => CLK_28, S => zxn_cpu_speed(0), O => CLK_i1);
   BUFGMUX1_i2 : BUFGMUX_1 port map (I0 => CLK_i0, I1 => CLK_i1, S => zxn_cpu_speed(1), O => CLK_CPU);

   -- hdmi clocks (official: frame-locked to the machine's video frame per timing mode)

   -- The official top stops the HDMI clocks in VGA 2..6 (its system clock is reprogrammed to 29.5..33 MHz
   -- there).  This board has HDMI only and a fixed 28 MHz clock in every mode: HDMI runs in all of them
   -- (a card whose config.ini says timing=2..6, e.g. a card from a VGA machine, still gives a picture).
   reset_hdmi <= '0';

   CLKHDMI_PLL : entity work.hdmi_plle2
   port map (
      RST          => reset_hdmi,
      SSTEP        => zxn_hdmi_reset,
      CLKDRP       => CLK_50,
      V5060        => zxn_video_50_60,
      VMODEL       => zxn_machine_timing,
      CLKIN        => CLK_28,
      CLKIN_RDY_N  => clk_28_rdy_n,
      CLK0OUT      => CLK_HDMIx5,
      CLK0OUTB     => CLK_HDMIx5_n,
      CLK1OUT      => CLK_HDMI,
      VALID        => clk_hdmi_valid
   );

   ------------------------------------------------------------
   -- RESETS --------------------------------------------------
   ------------------------------------------------------------

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         sw_s <= sw_s(0) & not reset_button;
         -- SW3 debounce: a level must hold for 2^16 CLK_28 cycles (2.3 ms) before it counts; a single
         -- noisy edge never starts a machine reset (the pin also gets an internal pull-up, xdc)
         if sw_s(1) = sw_db then
            sw_cnt <= (others => '0');
         elsif sw_cnt = x"FFFF" then
            sw_db <= sw_s(1);
            sw_cnt <= (others => '0');
         else
            sw_cnt <= sw_cnt + 1;
         end if;
         hard_req_d <= hard_req;
         if hard_req = '1' and hard_req_d = '0' and not HARD_RESET_IPROG then
            hard_stretch <= (others => '1');
         elsif hard_stretch /= 0 then
            hard_stretch <= hard_stretch - 1;
         end if;
         if hard_req = '1' and HARD_RESET_IPROG then
            core_iprog <= '1';
         end if;
      end if;
   end process;

   rst_in <= '1' when locked = '0' or ctrl(0) = '1' or sw_db = '1' or hard_stretch /= 0 else '0';

   ------------------------------------------------------------
   -- THE MACHINE ---------------------------------------------
   ------------------------------------------------------------

   sys : entity work.zxn_system
   generic map (g_machine_id => g_machine_id, g_board_issue => g_board_issue, RAM_KB => RAM_KB)
   port map (
      CLK_28 => CLK_28, CLK_28_n => CLK_28_n, CLK_14 => CLK_14, CLK_7 => CLK_7, CLK_CPU => CLK_CPU,
      CLK_SD => CLK_SD, rst_in => rst_in,
      cpu_speed => zxn_cpu_speed, cpu_contend => zxn_clock_contend, cpu_clk_lsb => zxn_clock_lsb,
      reset_hard_req => hard_req, flashboot_req => open, flashboot_coreid => open,
      reset_hard_active => reset_hard_active, reset_active => reset_active,
      -- INPUT ctrl: b0 hold in reset (m65d `reset`), b1 NMI = the MEGA65's RESTORE bit, b3 drive
      -- (b3 is never set by m65d for other cores); b2 (m65d: CAPS LOCK state), b4 / b5 (cursor keys),
      -- b6 / b7 (MEGA65 SD hide, Ethernet remote) are ignored.  No reset button: F1 / F4 via PS/2
      btn_reset => '0', btn_multiface => ctrl(1), btn_drive => ctrl(3),
      kbd_valid => kbd_valid, kbd_byte => kbd_byte, kbd_full => kbd_full,
      mse_valid => mse_valid, mse_buttons => mse_buttons, mse_dx => mse_dx, mse_dy => mse_dy, mse_dz => mse_dz,
      joy_left => joy_left, joy_right => joy_right,
      sd_rd_req => sd_rd_req, sd_wr_req => sd_wr_req, sd_lba => sd_lba, sd_seq => sd_seq,
      sd_rd_ready => sd_rd_ready, sd_rd_error => sd_rd_error, sd_wr_ack => sd_wr_ack, sd_wr_nak => sd_wr_nak,
      sd_rbuf_addr => sd_rbuf_addr, sd_rbuf_data => sd_rbuf_data,
      sd_wbuf_we => sd_wbuf_we, sd_wbuf_addr => sd_wbuf_addr, sd_wbuf_data => sd_wbuf_data,
      sd_inited => sd_inited, sd_cmd_count => sd_cmd_count, sd_last_cmd => sd_last_cmd,
      uart0_rx => '1', uart0_tx => open,
      rgb => zxn_rgb, rgb_vs_n => zxn_rgb_vs_n, rgb_hs_n => zxn_rgb_hs_n, rgb_blank_n => zxn_rgb_blank_n,
      video_50_60 => zxn_video_50_60, video_scanlines => zxn_video_scanlines, video_mode => zxn_video_mode,
      machine_timing => zxn_machine_timing, hdmi_reset => zxn_hdmi_reset, hdmi_pixel_en => zxn_hdmi_pixel_en,
      hdmi_lock => zxn_hdmi_lock,
      audio_L => zxn_audio_L, audio_R => zxn_audio_R, hdmi_audio_en => zxn_hdmi_audio,
      xdna_load => xdna_load, xdna_shift => xdna_shift, xdna_do => xdna_out(7),
      xadc_reset => xadc_reset, xadc_den => xadc_den, xadc_daddr => xadc_daddr, xadc_dwe => xadc_dwe,
      xadc_drdy => xadc_drdy, xadc_di => xadc_di, xadc_do => xadc_do, xadc_busy => xadc_busy,
      xadc_eoc => xadc_eoc, xadc_eos => xadc_eos, xadc_convst => xadc_convst
   );

   ------------------------------------------------------------
   -- HDMI (official top) -------------------------------------
   ------------------------------------------------------------

   process (zxn_video_50_60)
   begin
      if zxn_video_50_60 = '0' then
         hdmi_min_hsync   <= to_unsigned(12, 10);
         hdmi_max_hsync   <= to_unsigned(75, 10);
         hdmi_min_hactive <= to_unsigned(144, 10);
         hdmi_max_hc      <= to_unsigned(863, 10);
         hdmi_min_vsync   <= to_unsigned(5, 10);
         hdmi_max_vsync   <= to_unsigned(9, 10);
         hdmi_min_vactive <= to_unsigned(49, 10);
         hdmi_max_vc      <= to_unsigned(624, 10);
      else
         hdmi_min_hsync   <= to_unsigned(16, 10);
         hdmi_max_hsync   <= to_unsigned(77, 10);
         hdmi_min_hactive <= to_unsigned(138, 10);
         hdmi_max_hc      <= to_unsigned(857, 10);
         hdmi_min_vsync   <= to_unsigned(9, 10);
         hdmi_max_vsync   <= to_unsigned(14, 10);
         hdmi_min_vactive <= to_unsigned(45, 10);
         hdmi_max_vc      <= to_unsigned(524, 10);
      end if;
   end process;

   hdmi_frame : entity work.hdmi_frame
   port map (
      i_reset_async_n  => clk_hdmi_valid,
      i_scanlines      => zxn_video_scanlines,
      i_CLK_RGB        => CLK_14,
      i_CLK_RGB_EN     => zxn_hdmi_pixel_en,
      i_rgb_sync       => zxn_hdmi_lock,
      i_rgb            => zxn_rgb,
      i_CLK_HDMI       => CLK_HDMI,
      o_blank          => toHDMI_blank,
      o_vsync_n        => toHDMI_vsync,
      o_hsync_n        => toHDMI_hsync,
      o_rgb            => toHDMI_rgb,
      i_HACTIVE        => std_logic_vector(hdmi_min_hactive),
      i_HSYNC_BEG      => std_logic_vector(hdmi_min_hsync),
      i_HSYNC_END      => std_logic_vector(hdmi_max_hsync),
      i_HLAST          => std_logic_vector(hdmi_max_hc),
      i_VACTIVE        => std_logic_vector(hdmi_min_vactive),
      i_VSYNC_BEG      => std_logic_vector(hdmi_min_vsync),
      i_VSYNC_END      => std_logic_vector(hdmi_max_vsync),
      i_VLAST          => std_logic_vector(hdmi_max_vc)
   );

   process (CLK_HDMI)
   begin
      if rising_edge(CLK_HDMI) then
         tst_hs_d <= toHDMI_hsync;
         tst_vs_d <= toHDMI_vsync;
         if toHDMI_hsync = '0' and tst_hs_d = '1' then
            tst_x <= (others => '0');
         elsif toHDMI_blank = '0' and tst_x /= 1023 then
            tst_x <= tst_x + 1;
         end if;
         -- active line count within the frame (HDMI_TEST = 2)
         if toHDMI_vsync = '0' and tst_vs_d = '1' then
            tst_y <= (others => '0');
            tst_line_act <= '0';
         elsif toHDMI_hsync = '0' and tst_hs_d = '1' then
            if tst_line_act = '1' and tst_y /= 1023 then
               tst_y <= tst_y + 1;
            end if;
            tst_line_act <= '0';
         elsif toHDMI_blank = '0' then
            tst_line_act <= '1';
         end if;
      end if;
   end process;

   hdmi_rgb <= toHDMI_rgb when HDMI_TEST = 0 or (HDMI_TEST = 1 and tst_x >= 96) else
               "111000000" when HDMI_TEST = 1 and tst_x < 32 else
               "000111000" when HDMI_TEST = 1 and tst_x < 64 else
               "000000111" when HDMI_TEST = 1 else
               (others => not tst_x(0)) when tst_x < 360 else
               (others => not tst_y(0));

   hdmi : entity work.hdmi
   generic map (FREQ => 27000000, FS => 48000, CTS => 27000, N => 6144)
   port map (
      I_CLK_PIXEL    => CLK_HDMI,
      I_R            => hdmi_rgb(8 downto 6) & hdmi_rgb(8 downto 6) & hdmi_rgb(8 downto 7),
      I_G            => hdmi_rgb(5 downto 3) & hdmi_rgb(5 downto 3) & hdmi_rgb(5 downto 4),
      I_B            => hdmi_rgb(2 downto 0) & hdmi_rgb(2 downto 0) & hdmi_rgb(2 downto 1),
      I_BLANK        => toHDMI_blank,
      I_HSYNC        => toHDMI_hsync,
      I_VSYNC        => toHDMI_vsync,
      I_576P_N       => zxn_video_50_60,
      I_AUDIO_ENABLE => zxn_hdmi_audio,
      I_AUDIO_PCM_L  => pcm_L,
      I_AUDIO_PCM_R  => pcm_R,
      O_RED          => tdms_r,
      O_GREEN        => tdms_g,
      O_BLUE         => tdms_b
   );

   -- HDMI audio without the DC offset of the official path ('0' & mix & "00": the unsigned mix rests at
   -- e.g. 1664, i.e. a constant 6656 in the signed PCM): a first-order DC blocker, corner 8.5 Hz
   -- (the input sample is held while the machine is in reset and for 1024 clocks after it: a reset
   -- zeroes the mix, which would otherwise come out as a click)
   dcb_l : entity work.zxn_dcblock port map (clk => CLK_28, x => zxn_audio_L, hold => aud_hold, y => dcbo_L);
   dcb_r : entity work.zxn_dcblock port map (clk => CLK_28, x => zxn_audio_R, hold => aud_hold, y => dcbo_R);
   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         if reset_active = '1' then
            aud_hcnt <= (others => '1');
         elsif aud_hcnt /= 0 then
            aud_hcnt <= aud_hcnt - 1;
         end if;
         if reset_active = '1' or aud_hcnt /= 0 then
            aud_hold <= '1';
         else
            aud_hold <= '0';
         end if;
      end if;
   end process;
   -- mailbox DIAG b0 = 1: the official path ('0' & mix & "00") instead (diagnosis, run time)
   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         diag_bypass <= diag_bypass(0) & mb_diag(0);
         if diag_bypass(1) = '1' then
            pcm_L <= '0' & zxn_audio_L & "00";
            pcm_R <= '0' & zxn_audio_R & "00";
         else
            pcm_L <= dcbo_L;
            pcm_R <= dcbo_R;
         end if;
      end if;
   end process;

   -- reset diagnosis: each source of rst_in, the machine's reset entries, and CLK_28 cycles with the
   -- mix at 0 outside a reset (should stay 0)
   process (CLK_50)
   begin
      if rising_edge(CLK_50) then
         lock50_d <= locked;
         if lock50_d = '1' and locked = '0' and n_lock /= x"FFFF" then
            n_lock <= n_lock + 1;
         end if;
      end if;
   end process;

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         ctrl0_s <= ctrl0_s(1 downto 0) & ctrl(0);
         if ctrl0_s(1) = '1' and ctrl0_s(2) = '0' and n_ctrl0 /= x"FFFF" then n_ctrl0 <= n_ctrl0 + 1; end if;
         sw_d <= sw_db;
         if sw_db = '1' and sw_d = '0' and n_sw /= x"FFFF" then n_sw <= n_sw + 1; end if;
         hard_d2 <= hard_req;
         if hard_req = '1' and hard_d2 = '0' and n_hard /= x"FFFF" then n_hard <= n_hard + 1; end if;
         ract_d <= reset_active;
         if reset_active = '1' and ract_d = '0' and n_reset /= x"FFFF" then n_reset <= n_reset + 1; end if;
         if reset_active = '0' and unsigned(zxn_audio_L) = 0 and n_zero /= x"FFFF" then n_zero <= n_zero + 1; end if;
      end if;
   end process;

   -- J11 Sipeed DVI Pmod: lanes 3 (clock) and 1 (green) have P / N swapped on the board
   hdmio : entity work.hdmi_out_k325t
   generic map (INVERT => "1010")
   port map (
      clock_pixel_i  => CLK_HDMI,
      clock_tdms_i   => CLK_HDMIx5,
      clock_tdms_n_i => CLK_HDMIx5_n,
      red_i          => tdms_r,
      green_i        => tdms_g,
      blue_i         => tdms_b,
      tmds_out_p     => hdmi_p,
      tmds_out_n     => hdmi_n
   );

   tmds_clk_p <= hdmi_p(3); tmds_clk_n <= hdmi_n(3);
   tmds_data_p <= hdmi_p(2 downto 0); tmds_data_n <= hdmi_n(2 downto 0);

   ------------------------------------------------------------
   -- LINUX MODULE BRIDGE -------------------------------------
   ------------------------------------------------------------

   mbox : entity work.zxn_mailbox
   port map (
      clkbr => clkbr, rx_we => mb_we, rx_waddr => mb_waddr, rx_wdata => mb_wdata, rx_push => mb_push,
      rx_len => mb_len, rx_free => mb_free,
      clk => CLK_28, kbd_valid => kbd_valid, kbd_byte => kbd_byte, kbd_full => kbd_full,
      mse_valid => mse_valid, mse_buttons => mse_buttons, mse_dx => mse_dx, mse_dy => mse_dy, mse_dz => mse_dz,
      joy_left => joy_left, joy_right => joy_right, diag => mb_diag, frames => mb_frames, dropped => mb_dropped
   );

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         vs_d <= zxn_rgb_vs_n;
         if zxn_rgb_vs_n = '0' and vs_d = '1' then
            vsync_count <= vsync_count + 1;
         end if;
      end if;
   end process;

   -- STATUS 60: b0 sd card initialised, b1 hdmi clocks valid, b2 machine in reset, b3 hard reset,
   -- b5:4 cpu speed, b6 50/60 Hz, b7 module's reset hold (INPUT ctrl b0)
   flags <= ctrl(0) & zxn_video_50_60 & zxn_cpu_speed & reset_hard_active & reset_active & clk_hdmi_valid & sd_inited;

   bridge : entity work.rk_bridge_zxn
   generic map (CORE_ID => x"06")
   port map (
      clk => clkbr, cpuclk => CLK_SD,
      spi_sck => rk_sck, spi_cs_n => rk_cs_n, spi_mosi => rk_mosi, spi_miso => rk_miso,
      sd_rd_req => br_rd_req, sd_wr_req => br_wr_req, sd_lba => std_logic_vector(sd_lba),
      sd_seq => std_logic_vector(sd_seq), sd_inited => sd_inited, sd_cmd_cnt => std_logic_vector(sd_cmd_count),
      sd_last_cmd => std_logic_vector(sd_last_cmd),
      sd_rd_ready => sd_rd_ready, sd_rd_error => sd_rd_error, sd_wr_ack => sd_wr_ack, sd_wr_nak => sd_wr_nak,
      rbuf_addr => std_logic_vector(sd_rbuf_addr), rbuf_data => sd_rbuf_data,
      wbuf_we => sd_wbuf_we, wbuf_addr => std_logic_vector(sd_wbuf_addr), wbuf_data => sd_wbuf_data,
      ctrl => ctrl,
      video_diag => flags & ("0000" & mb_free) & std_logic_vector(sd_last_cmd) & mb_frames,
      video_diag2 => x"4E" & x"01" & std_logic_vector(vsync_count) & ("00" & zxn_video_mode & zxn_machine_timing) &
                     std_logic_vector(sd_cmd_count) & x"00" & mb_dropped,
      video_sel => video_sel,
      -- STATUS 72..83: reset diagnosis counters (16 bits each, big endian): MMCM lock drops, INPUT ctrl
      -- b0 assertions, SW3 presses, hard-reset requests, machine reset entries, CLK_28 cycles with the
      -- audio mix at 0 outside a reset; 84: b0 = audio DC blocker bypassed
      core_stat => std_logic_vector(n_lock) & std_logic_vector(n_ctrl0) & std_logic_vector(n_sw) &
                   std_logic_vector(n_hard) & std_logic_vector(n_reset) & std_logic_vector(n_zero) &
                   ("000000" & ADV_BIT & diag_bypass(1)) & (535 downto 0 => '0'),
      core_stat2 => (others => '0'),
      -- STATUS 51: b7 = 1 valid, b0 = 0: no Linux picture receiver (the module shows its own picture
      -- on its own HDMI port; this core never drives the former BT.656 pins)
      caps => x"80",
      iprog_toggle => br_iprog_toggle, iprog_addr => br_iprog_addr,
      core_rx_free => mb_free, core_rx_we => mb_we, core_rx_waddr => mb_waddr, core_rx_wdata => mb_wdata,
      core_rx_push => mb_push, core_rx_len => mb_len, spi_active => bridge_active
   );

   -- IPROG: the module's (bridge command 0x60) or, with HARD_RESET_IPROG, the core's hard reset
   br_rd_req <= sd_rd_req when SD_SERVICE /= 0 else '0';
   br_wr_req <= sd_wr_req when SD_SERVICE /= 0 else '0';

   iprog_toggle <= br_iprog_toggle xor core_iprog;
   iprog_addr <= HARD_RESET_ADDR when core_iprog = '1' else br_iprog_addr;

   iprog : entity work.rk_iprog port map (clk => CLK_28, iprog_toggle => iprog_toggle, iprog_addr => iprog_addr);

   ------------------------------------------------------------
   -- XILINX PERIPHERALS (official top) -----------------------
   ------------------------------------------------------------

   xdna_mod : DNA_PORT
   generic map (SIM_DNA_VALUE => X"101100111000111")
   port map (DOUT => xdna_do, CLK => CLK_28, DIN => '0', READ => xdna_load, SHIFT => xdna_shift);

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         if xdna_load = '1' then
            xdna_out <= X"39";   -- 57 bits in the 7 series identifier
         elsif xdna_shift = '1' then
            xdna_out <= xdna_out(6 downto 0) & xdna_do;
         end if;
      end if;
   end process;

   xadc_mod : XADC
   generic map (
      INIT_40 => X"0000", INIT_41 => X"00F0", INIT_42 => X"0000", INIT_48 => X"0000", INIT_49 => X"0000",
      INIT_4A => X"0000", INIT_4B => X"0000", INIT_4C => X"0000", INIT_4D => X"0000", INIT_4E => X"0000",
      INIT_4F => X"0000", INIT_50 => X"0000", INIT_51 => X"0000", INIT_52 => X"0000", INIT_53 => X"0000",
      INIT_54 => X"0000", INIT_55 => X"0000", INIT_56 => X"0000", INIT_57 => X"0000", INIT_58 => X"0000",
      INIT_5C => X"0000"
   )
   port map (
      ALM => open, OT => open, BUSY => xadc_busy, CHANNEL => open, EOC => xadc_eoc, EOS => xadc_eos,
      JTAGBUSY => open, JTAGLOCKED => open, JTAGMODIFIED => open, MUXADDR => open,
      VAUXN => (others => '0'), VAUXP => (others => '0'),
      CONVST => xadc_convst, CONVSTCLK => '0', RESET => xadc_reset, VN => '0', VP => '0',
      DCLK => CLK_28, DADDR => xadc_daddr, DWE => xadc_dwe, DEN => xadc_den, DRDY => xadc_drdy,
      DI => xadc_di, DO => xadc_do
   );

   ------------------------------------------------------------
   -- LEDS ----------------------------------------------------
   ------------------------------------------------------------

   process (CLK_28)
   begin
      if rising_edge(CLK_28) then
         heartbeat <= heartbeat + 1;
      end if;
   end process;

   led <= bridge_active & (not reset_active) & heartbeat(24);

end architecture;
