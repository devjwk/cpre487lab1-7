----------------------------------------------------------------------------------
-- [Iter4 v3] Added: SparTen-Style 1-bit Bitmask Encoder
--
-- Packs 8 consecutive INT8 activations into:
--   - 1 mask byte (bit i = '1' if pixel i /= zero_point, else '0')
--   - 1 non-zero value byte per non-zero activation
-- Guaranteed worst-case size <= 1.125x raw; uniquely fits Conv2 under 64 KB (55.7 KB).
--
-- CPRE 4870 Term Project (Jongwoo Kim, Team 06)
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity bitmask_encoder is
    port(
        clk         : in  std_logic;
        rst         : in  std_logic;
        zero_point  : in  std_logic_vector(7 downto 0);

        in_valid    : in  std_logic;
        in_last     : in  std_logic;
        in_data     : in  std_logic_vector(7 downto 0);

        -- Compressed non-zero value stream
        nz_valid    : out std_logic;
        nz_data     : out std_logic_vector(7 downto 0);

        -- Packed 8-bit bitmask stream (1 byte emitted every 8 inputs or on in_last)
        mask_valid  : out std_logic;
        mask_last   : out std_logic;
        mask_byte   : out std_logic_vector(7 downto 0)
    );
end bitmask_encoder;

architecture Behavioral of bitmask_encoder is
    signal r_mask_acc   : std_logic_vector(7 downto 0) := (others => '0');
    signal r_bit_cnt    : unsigned(2 downto 0) := (others => '0');

    signal r_nz_valid   : std_logic := '0';
    signal r_nz_data    : std_logic_vector(7 downto 0) := (others => '0');
    signal r_mask_valid : std_logic := '0';
    signal r_mask_last  : std_logic := '0';
    signal r_mask_byte  : std_logic_vector(7 downto 0) := (others => '0');
begin

    nz_valid   <= r_nz_valid;
    nz_data    <= r_nz_data;
    mask_valid <= r_mask_valid;
    mask_last  <= r_mask_last;
    mask_byte  <= r_mask_byte;

    process(clk)
        variable v_mask_next : std_logic_vector(7 downto 0);
        variable v_is_nz     : std_logic;
    begin
        if rising_edge(clk) then
            if (rst = '1') then
                r_mask_acc   <= (others => '0');
                r_bit_cnt    <= (others => '0');
                r_nz_valid   <= '0';
                r_nz_data    <= (others => '0');
                r_mask_valid <= '0';
                r_mask_last  <= '0';
                r_mask_byte  <= (others => '0');
            else
                r_nz_valid   <= '0';
                r_mask_valid <= '0';
                r_mask_last  <= '0';

                if (in_valid = '1') then
                    if (in_data /= zero_point) then
                        v_is_nz    := '1';
                        r_nz_valid <= '1';
                        r_nz_data  <= in_data;
                    else
                        v_is_nz := '0';
                    end if;

                    v_mask_next := r_mask_acc;
                    v_mask_next(to_integer(r_bit_cnt)) := v_is_nz;

                    if (r_bit_cnt = 7 or in_last = '1') then
                        r_mask_valid <= '1';
                        r_mask_last  <= in_last;
                        r_mask_byte  <= v_mask_next;
                        r_mask_acc   <= (others => '0');
                        r_bit_cnt    <= (others => '0');
                    else
                        r_mask_acc <= v_mask_next;
                        r_bit_cnt  <= r_bit_cnt + 1;
                    end if;
                end if;
            end if;
        end if;
    end process;

end Behavioral;
