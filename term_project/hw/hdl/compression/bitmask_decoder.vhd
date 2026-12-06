----------------------------------------------------------------------------------
-- [Iter4 v3] Added: SparTen-Style 1-bit Bitmask Decoder
--
-- Reconstructs lossless 8-bit activation stream (1 pixel/cycle) from:
--   - 8-bit bitmask byte (mask_in)
--   - Non-zero value stream (nz_in, consumed only when mask bit = '1')
--
-- CPRE 4870 Term Project (Jongwoo Kim, Team 06)
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity bitmask_decoder is
    port(
        clk         : in  std_logic;
        rst         : in  std_logic;
        zero_point  : in  std_logic_vector(7 downto 0);

        mask_valid  : in  std_logic;
        mask_ready  : out std_logic;
        mask_byte   : in  std_logic_vector(7 downto 0);

        nz_valid    : in  std_logic;
        nz_ready    : out std_logic;
        nz_data     : in  std_logic_vector(7 downto 0);

        out_valid   : out std_logic;
        out_data    : out std_logic_vector(7 downto 0)
    );
end bitmask_decoder;

architecture Behavioral of bitmask_decoder is
    signal r_active    : std_logic := '0';
    signal r_mask      : std_logic_vector(7 downto 0) := (others => '0');
    signal r_bit_idx   : unsigned(2 downto 0) := (others => '0');

    signal s_cur_bit   : std_logic;
    signal s_can_step  : std_logic;

    signal r_out_valid : std_logic := '0';
    signal r_out_data  : std_logic_vector(7 downto 0) := (others => '0');
begin

    mask_ready <= '1' when (r_active = '0' and rst = '0') else '0';
    s_cur_bit  <= r_mask(to_integer(r_bit_idx));
    s_can_step <= '1' when (r_active = '1' and (s_cur_bit = '0' or nz_valid = '1')) else '0';
    nz_ready   <= '1' when (r_active = '1' and s_cur_bit = '1' and rst = '0') else '0';

    out_valid  <= r_out_valid;
    out_data   <= r_out_data;

    process(clk)
    begin
        if rising_edge(clk) then
            if (rst = '1') then
                r_active    <= '0';
                r_mask      <= (others => '0');
                r_bit_idx   <= (others => '0');
                r_out_valid <= '0';
                r_out_data  <= (others => '0');
            else
                r_out_valid <= '0';

                if (r_active = '0') then
                    if (mask_valid = '1') then
                        r_mask    <= mask_byte;
                        r_bit_idx <= (others => '0');
                        r_active  <= '1';
                    end if;
                elsif (s_can_step = '1') then
                    r_out_valid <= '1';
                    if (s_cur_bit = '1') then
                        r_out_data <= nz_data;
                    else
                        r_out_data <= zero_point;
                    end if;

                    if (r_bit_idx = 7) then
                        r_active  <= '0';
                        r_bit_idx <= (others => '0');
                    else
                        r_bit_idx <= r_bit_idx + 1;
                    end if;
                end if;
            end if;
        end if;
    end process;

end Behavioral;
