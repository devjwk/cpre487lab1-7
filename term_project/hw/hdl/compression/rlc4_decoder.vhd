----------------------------------------------------------------------------------
-- [Iter4 v3] Added: Eyeriss-Style k=4-bit Zero-Run RLC Decoder
--
-- Expands 12-bit (4-bit zero_run, 8-bit value) symbols back into lossless INT8
-- activation stream: emits 'run' copies of zero_point, then 'val' if val /= zp.
--
-- CPRE 4870 Term Project (Jongwoo Kim, Team 06)
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity rlc4_decoder is
    port(
        clk         : in  std_logic;
        rst         : in  std_logic;
        zero_point  : in  std_logic_vector(7 downto 0);

        in_valid    : in  std_logic;
        in_ready    : out std_logic;
        in_last     : in  std_logic;
        in_sym      : in  std_logic_vector(11 downto 0);

        out_valid   : out std_logic;
        out_last    : out std_logic;
        out_data    : out std_logic_vector(7 downto 0)
    );
end rlc4_decoder;

architecture Behavioral of rlc4_decoder is
    type state_t is (ST_IDLE, ST_EMIT_ZEROS, ST_EMIT_VAL);
    signal r_state     : state_t := ST_IDLE;
    signal r_rem_zeros : unsigned(3 downto 0) := (others => '0');
    signal r_val       : std_logic_vector(7 downto 0) := (others => '0');
    signal r_has_val   : std_logic := '0';
    signal r_last      : std_logic := '0';

    signal r_out_valid : std_logic := '0';
    signal r_out_last  : std_logic := '0';
    signal r_out_data  : std_logic_vector(7 downto 0) := (others => '0');
begin

    in_ready  <= '1' when (r_state = ST_IDLE and rst = '0') else '0';
    out_valid <= r_out_valid;
    out_last  <= r_out_last;
    out_data  <= r_out_data;

    process(clk)
        variable v_run     : unsigned(3 downto 0);
        variable v_val     : std_logic_vector(7 downto 0);
        variable v_has_val : std_logic;
    begin
        if rising_edge(clk) then
            if (rst = '1') then
                r_state     <= ST_IDLE;
                r_rem_zeros <= (others => '0');
                r_val       <= (others => '0');
                r_has_val   <= '0';
                r_last      <= '0';
                r_out_valid <= '0';
                r_out_last  <= '0';
                r_out_data  <= (others => '0');
            else
                r_out_valid <= '0';
                r_out_last  <= '0';

                case r_state is
                    when ST_IDLE =>
                        if (in_valid = '1') then
                            v_run := unsigned(in_sym(11 downto 8));
                            v_val := in_sym(7 downto 0);
                            if (v_val /= zero_point) then
                                v_has_val := '1';
                            else
                                v_has_val := '0';
                            end if;

                            r_val     <= v_val;
                            r_has_val <= v_has_val;
                            r_last    <= in_last;

                            if (v_run = 0) then
                                -- No preceding zeros: emit non-zero value immediately
                                r_out_valid <= '1';
                                r_out_data  <= v_val;
                                r_out_last  <= in_last;
                                r_state     <= ST_IDLE;
                            elsif (v_run = 1) then
                                -- Emit single zero now; emit non-zero next cycle if present
                                r_out_valid <= '1';
                                r_out_data  <= zero_point;
                                if (v_has_val = '1') then
                                    r_out_last <= '0';
                                    r_state    <= ST_EMIT_VAL;
                                else
                                    r_out_last <= in_last;
                                    r_state    <= ST_IDLE;
                                end if;
                            else
                                -- Emit first zero now, then remaining (v_run - 1) zeros
                                r_out_valid <= '1';
                                r_out_data  <= zero_point;
                                r_out_last  <= '0';
                                r_rem_zeros <= v_run - 1;
                                r_state     <= ST_EMIT_ZEROS;
                            end if;
                        end if;

                    when ST_EMIT_ZEROS =>
                        r_out_valid <= '1';
                        r_out_data  <= zero_point;
                        if (r_rem_zeros = 1) then
                            if (r_has_val = '1') then
                                r_out_last <= '0';
                                r_state    <= ST_EMIT_VAL;
                            else
                                r_out_last <= r_last;
                                r_state    <= ST_IDLE;
                            end if;
                        else
                            r_out_last  <= '0';
                            r_rem_zeros <= r_rem_zeros - 1;
                        end if;

                    when ST_EMIT_VAL =>
                        r_out_valid <= '1';
                        r_out_data  <= r_val;
                        r_out_last  <= r_last;
                        r_state     <= ST_IDLE;
                end case;
            end if;
        end if;
    end process;

end Behavioral;
