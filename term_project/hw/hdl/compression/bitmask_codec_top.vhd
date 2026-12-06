----------------------------------------------------------------------------------
-- [Iter4 v3] Added: Top-level wrapper combining bitmask_encoder + bitmask_decoder
-- Used for standalone Out-of-Context (OOC) Vivado PPA benchmarking at 100 MHz.
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity bitmask_codec_top is
    port(
        clk            : in  std_logic;
        rst            : in  std_logic;
        zero_point     : in  std_logic_vector(7 downto 0);

        enc_in_valid   : in  std_logic;
        enc_in_last    : in  std_logic;
        enc_in_data    : in  std_logic_vector(7 downto 0);
        enc_nz_valid   : out std_logic;
        enc_nz_data    : out std_logic_vector(7 downto 0);
        enc_mask_valid : out std_logic;
        enc_mask_last  : out std_logic;
        enc_mask_byte  : out std_logic_vector(7 downto 0);

        dec_mask_valid : in  std_logic;
        dec_mask_ready : out std_logic;
        dec_mask_byte  : in  std_logic_vector(7 downto 0);
        dec_nz_valid   : in  std_logic;
        dec_nz_ready   : out std_logic;
        dec_nz_data    : in  std_logic_vector(7 downto 0);
        dec_out_valid  : out std_logic;
        dec_out_data   : out std_logic_vector(7 downto 0)
    );
end bitmask_codec_top;

architecture Structural of bitmask_codec_top is
begin
    u_enc: entity work.bitmask_encoder
        port map(
            clk        => clk,
            rst        => rst,
            zero_point => zero_point,
            in_valid   => enc_in_valid,
            in_last    => enc_in_last,
            in_data    => enc_in_data,
            nz_valid   => enc_nz_valid,
            nz_data    => enc_nz_data,
            mask_valid => enc_mask_valid,
            mask_last  => enc_mask_last,
            mask_byte  => enc_mask_byte
        );

    u_dec: entity work.bitmask_decoder
        port map(
            clk        => clk,
            rst        => rst,
            zero_point => zero_point,
            mask_valid => dec_mask_valid,
            mask_ready => dec_mask_ready,
            mask_byte  => dec_mask_byte,
            nz_valid   => dec_nz_valid,
            nz_ready   => dec_nz_ready,
            nz_data    => dec_nz_data,
            out_valid  => dec_out_valid,
            out_data   => dec_out_data
        );
end Structural;
