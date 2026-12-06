----------------------------------------------------------------------------------
-- [Iter4 v3] Added: Top-level wrapper combining rlc4_encoder + rlc4_decoder
-- Used for standalone Out-of-Context (OOC) Vivado PPA benchmarking at 100 MHz.
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;

entity rlc4_codec_top is
    port(
        clk            : in  std_logic;
        rst            : in  std_logic;
        zero_point     : in  std_logic_vector(7 downto 0);

        enc_in_valid   : in  std_logic;
        enc_in_last    : in  std_logic;
        enc_in_data    : in  std_logic_vector(7 downto 0);
        enc_out_valid  : out std_logic;
        enc_out_last   : out std_logic;
        enc_out_sym    : out std_logic_vector(11 downto 0);

        dec_in_valid   : in  std_logic;
        dec_in_ready   : out std_logic;
        dec_in_last    : in  std_logic;
        dec_in_sym     : in  std_logic_vector(11 downto 0);
        dec_out_valid  : out std_logic;
        dec_out_last   : out std_logic;
        dec_out_data   : out std_logic_vector(7 downto 0)
    );
end rlc4_codec_top;

architecture Structural of rlc4_codec_top is
begin
    u_enc: entity work.rlc4_encoder
        port map(
            clk        => clk,
            rst        => rst,
            zero_point => zero_point,
            in_valid   => enc_in_valid,
            in_last    => enc_in_last,
            in_data    => enc_in_data,
            out_valid  => enc_out_valid,
            out_last   => enc_out_last,
            out_sym    => enc_out_sym
        );

    u_dec: entity work.rlc4_decoder
        port map(
            clk        => clk,
            rst        => rst,
            zero_point => zero_point,
            in_valid   => dec_in_valid,
            in_ready   => dec_in_ready,
            in_last    => dec_in_last,
            in_sym     => dec_in_sym,
            out_valid  => dec_out_valid,
            out_last   => dec_out_last,
            out_data   => dec_out_data
        );
end Structural;
