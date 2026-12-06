----------------------------------------------------------------------------------
-- [Iter4 v3] Added: Eyeriss-Style k=4-bit Zero-Run RLC Encoder
--
-- Packs sparse INT8 activations into 12-bit symbols:
--   sym(11 downto 8) = 4-bit zero_run_count (0..15)
--   sym(7 downto 0)  = 8-bit activation value (or zero_point on max-run/flush)
-- Matches Iteration 1 DSE optimal k*=4 for Conv2 (112.5 KB peak activation).
--
-- CPRE 4870 Term Project (Jongwoo Kim, Team 06)
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity rlc4_encoder is
    port(
        clk         : in  std_logic;
        rst         : in  std_logic;
        zero_point  : in  std_logic_vector(7 downto 0);

        in_valid    : in  std_logic;
        in_last     : in  std_logic;
        in_data     : in  std_logic_vector(7 downto 0);

        out_valid   : out std_logic;
        out_last    : out std_logic;
        out_sym     : out std_logic_vector(11 downto 0) -- [11:8]=run(0..15), [7:0]=val
    );
end rlc4_encoder;

architecture Behavioral of rlc4_encoder is
    signal r_run       : unsigned(3 downto 0) := (others => '0');
    signal r_out_valid : std_logic := '0';
    signal r_out_last  : std_logic := '0';
    signal r_out_sym   : std_logic_vector(11 downto 0) := (others => '0');
begin

    out_valid <= r_out_valid;
    out_last  <= r_out_last;
    out_sym   <= r_out_sym;

    process(clk)
        variable v_next_run : unsigned(3 downto 0);
    begin
        if rising_edge(clk) then
            if (rst = '1') then
                r_run       <= (others => '0');
                r_out_valid <= '0';
                r_out_last  <= '0';
                r_out_sym   <= (others => '0');
            else
                r_out_valid <= '0';
                r_out_last  <= '0';

                if (in_valid = '1') then
                    if (in_data = zero_point) then
                        v_next_run := r_run + 1;
                        if (v_next_run = 15 or in_last = '1') then
                            -- Emit max zero-run (15) or flush trailing zeros at end of stream
                            r_out_valid <= '1';
                            r_out_last  <= in_last;
                            r_out_sym   <= std_logic_vector(v_next_run) & zero_point;
                            r_run       <= (others => '0');
                        else
                            r_run <= v_next_run;
                        end if;
                    else
                        -- Emit (preceding zero run, non-zero value)
                        r_out_valid <= '1';
                        r_out_last  <= in_last;
                        r_out_sym   <= std_logic_vector(r_run) & in_data;
                        r_run       <= (others => '0');
                    end if;
                end if;
            end if;
        end if;
    end process;

end Behavioral;
