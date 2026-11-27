-- OpenX32 - shared, vendor-independent audio routing integration
-- Copyright 2026 OpenMixerProject
-- SPDX-License-Identifier: GPL-3.0-only
--
-- TDM8, 24-bit samples in 32-bit slots. The board supplies the original
-- phase-related matrix clock, bit clock and frame sync. No clock generation,
-- resynchronization, reset or additional pipeline stages are introduced here.

library ieee;
use ieee.std_logic_1164.all;

entity audio_router is
	generic (
		TDM_RECEIVER : positive := 20;
		TDM_SENDER   : positive := 20
	);
	port (
		clk         : in std_logic;
		bclk        : in std_logic;
		fsync       : in std_logic;
		i_spi_ncs   : in std_logic;
		i_spi_clk   : in std_logic;
		i_spi_data  : in std_logic;
		o_spi_data  : out std_logic;
		tdm_in      : in std_logic_vector(TDM_RECEIVER - 1 downto 0);
		tdm_out     : out std_logic_vector(TDM_SENDER - 1 downto 0);
		-- Parallel samples for the board's UltraNet/ACE output paths.
		output_data : out std_logic_vector(TDM_SENDER * 24 - 1 downto 0);
		config_bits : out std_logic_vector(7 downto 0)
	);
end entity audio_router;

architecture structural of audio_router is
	signal input_data   : std_logic_vector(TDM_RECEIVER * 24 - 1 downto 0);
	signal routed_data  : std_logic_vector(TDM_SENDER * 24 - 1 downto 0);
	signal cfg_wr_en    : std_logic;
	signal cfg_wr_addr  : std_logic_vector(7 downto 0);
	signal cfg_wr_data  : std_logic_vector(7 downto 0);
	signal channel_idx  : std_logic_vector(7 downto 0);
	signal read_addr    : std_logic_vector(7 downto 0);
	signal write_addr   : std_logic_vector(7 downto 0);
	signal ram_wr_en    : std_logic;
	signal ram_wr_data  : std_logic_vector(23 downto 0);
	signal ram_rd_data  : std_logic_vector(23 downto 0);
begin
	-- Keep the legacy SPI echo and 16-bit source/destination command format.
	o_spi_data <= i_spi_data;
	output_data <= routed_data;

	spi_receiver : entity work.spi_rx_routing
		port map (
			clk => clk,
			i_spi_ncs => i_spi_ncs,
			i_spi_clk => i_spi_clk,
			i_spi_data => i_spi_data,
			o_cfg_wr_en => cfg_wr_en,
			o_cfg_wr_addr => cfg_wr_addr,
			o_cfg_wr_data => cfg_wr_data
		);

	config_receiver : entity work.config_rxd
		port map (
			clk => clk,
			cfg_wr_en => cfg_wr_en,
			cfg_wr_addr => cfg_wr_addr,
			cfg_wr_data => cfg_wr_data,
			config_bits => config_bits
		);

	receiver : entity work.tdm_multichan_rx
		generic map (TDM_RECEIVER => TDM_RECEIVER, DATA_WIDTH => 24)
		port map (
			bclk => bclk,
			fsync => fsync,
			tdm_in => tdm_in,
			data_out => input_data
		);

	writer : entity work.audiomatrix_ram_write
		generic map (
			TDM_RECEIVER => TDM_RECEIVER,
			DATA_WIDTH => 24,
			NUM_INPUT_PORTS => TDM_RECEIVER * 8,
			ADDR_WIDTH => 8
		)
		port map (
			clk => clk,
			bclk => bclk,
			fsync => fsync,
			input_data => input_data,
			o_ram_write_addr => write_addr,
			o_ram_data => ram_wr_data,
			o_ram_wr_en => ram_wr_en
		);

	routing_ram : entity work.audiomatrix_routing_ram
		generic map (RAM_DEPTH => 256, ADDR_WIDTH => 8)
		port map (
			clk => clk,
			cfg_wr_addr => cfg_wr_addr,
			cfg_wr_data => cfg_wr_data,
			cfg_wr_en => cfg_wr_en,
			channel_idx => channel_idx,
			read_addr => read_addr
		);

	audio_ram : entity work.audiomatrix_ram
		generic map (DATA_WIDTH => 24, RAM_DEPTH => 256, ADDR_WIDTH => 8)
		port map (
			clk => clk,
			write_addr => write_addr,
			i_data => ram_wr_data,
			wr_en => ram_wr_en,
			read_addr => read_addr,
			o_data => ram_rd_data
		);

	reader : entity work.audiomatrix_ram_read
		generic map (
			TDM_SENDER => TDM_SENDER,
			DATA_WIDTH => 24,
			NUM_OUTPUT_PORTS => TDM_SENDER * 8,
			ADDR_WIDTH => 8
		)
		port map (
			clk => clk,
			bclk => bclk,
			fsync => fsync,
			ram_data => ram_rd_data,
			channel_idx_out => channel_idx,
			data_out => routed_data
		);

	transmitter : entity work.tdm_multichan_tx
		generic map (TDM_RECEIVER => TDM_SENDER, DATA_WIDTH => 24)
		port map (
			bclk => bclk,
			fsync => fsync,
			data_in => routed_data,
			tdm_out => tdm_out
		);
end architecture structural;
