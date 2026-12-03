----------------------------------------------------------------------------------
-- Input & Filter Index Generator
--
-- Gregory Ling, 2024
-- Implemented for CprE 487/587 Lab 7
-- [Iter2 v1] Extended with 1-bit Bitmask Lookahead Zero-Skipping & HW Counters
----------------------------------------------------------------------------------

library work;
library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity index_gen is
    generic(
        DIM_WIDTH : integer := 32;
        INPUT_ADDR_WIDTH : integer := 32;
        FILTER_ADDR_WIDTH : integer := 32;
        OUTPUT_ADDR_WIDTH : integer := 32
    );
    port(
        filter_w : in std_logic_vector(DIM_WIDTH-1 downto 0);
        filter_h : in std_logic_vector(DIM_WIDTH-1 downto 0);
        filter_c : in std_logic_vector(DIM_WIDTH-1 downto 0);
        output_w : in std_logic_vector(DIM_WIDTH-1 downto 0);
        output_h : in std_logic_vector(DIM_WIDTH-1 downto 0);
        input_end_diff_fw : in std_logic_vector(INPUT_ADDR_WIDTH-1 downto 0);
        input_end_diff_fh : in std_logic_vector(INPUT_ADDR_WIDTH-1 downto 0);
        input_end_diff_fc : in std_logic_vector(INPUT_ADDR_WIDTH-1 downto 0);
        input_end_diff_ow : in std_logic_vector(INPUT_ADDR_WIDTH-1 downto 0);

        -- [Iter2 v1] Added: Zero-skipping enable, 1-bit Bitmask BRAM read port, and HW counters
        skip_enable    : in  std_logic := '0';
        MASK_rd_en     : out std_logic;
        MASK_rd_addr   : out std_logic_vector(INPUT_ADDR_WIDTH-6 downto 0);
        MASK_rd_dout   : in  std_logic_vector(31 downto 0) := (others => '1');
        skipped_steps  : out std_logic_vector(31 downto 0);
        executed_steps : out std_logic_vector(31 downto 0);

        M_AXIS_TREADY : in std_logic;
        M_AXIS_TDATA_input_addr : out std_logic_vector(INPUT_ADDR_WIDTH-1 downto 0);
        M_AXIS_TDATA_filter_addr : out std_logic_vector(FILTER_ADDR_WIDTH-1 downto 0);
        M_AXIS_TLAST : out std_logic;
        M_AXIS_TVALID : out std_logic;

        conv_idle : in std_logic;
        rst : in std_logic;
        clk : in std_logic
    );
end index_gen;

architecture Behavioral of index_gen is

    signal r_fw : unsigned(DIM_WIDTH-1 downto 0);
    signal r_fh : unsigned(DIM_WIDTH-1 downto 0);
    signal r_fc : unsigned(DIM_WIDTH-1 downto 0);
    signal r_ow : unsigned(DIM_WIDTH-1 downto 0);
    signal r_oh : unsigned(DIM_WIDTH-1 downto 0);

    signal r_input_addr  : signed(INPUT_ADDR_WIDTH-1 downto 0);
    signal r_filter_addr : unsigned(FILTER_ADDR_WIDTH-1 downto 0);
    signal r_done        : std_logic;

    signal s_fw_last : std_logic;
    signal s_fh_last : std_logic;
    signal s_fc_last : std_logic;
    signal s_ow_last : std_logic;
    signal s_oh_last : std_logic;
    signal s_is_tlast : std_logic;
    signal s_active   : std_logic;

    -- [Iter2 v1] Added: 32-bit Bitmask word cache & fetch wait flag
    signal r_mask_word        : std_logic_vector(31 downto 0);
    signal r_cached_word_addr : std_logic_vector(INPUT_ADDR_WIDTH-6 downto 0);
    signal r_mask_valid       : std_logic;
    signal r_fetch_wait       : std_logic;
    signal s_cur_word_addr    : std_logic_vector(INPUT_ADDR_WIDTH-6 downto 0);
    signal s_cur_bit_idx      : integer range 0 to 31;
    signal s_mask_hit         : std_logic;
    signal s_cur_bit_nonzero  : std_logic;
    signal s_emit_valid       : std_logic;

    -- [Iter2 v1] Added: Per-pass HW performance counters (cleared on conv_idle falling edge)
    signal r_prev_idle        : std_logic;
    signal r_skipped_steps    : unsigned(31 downto 0);
    signal r_executed_steps   : unsigned(31 downto 0);

begin

    s_fw_last  <= '1' when (r_fw + 1 = unsigned(filter_w)) else '0';
    s_fh_last  <= '1' when (r_fh + 1 = unsigned(filter_h)) else '0';
    s_fc_last  <= '1' when (r_fc + 1 = unsigned(filter_c)) else '0';
    s_ow_last  <= '1' when (r_ow + 1 = unsigned(output_w)) else '0';
    s_oh_last  <= '1' when (r_oh + 1 = unsigned(output_h)) else '0';
    s_is_tlast <= s_fw_last and s_fh_last and s_fc_last;

    s_active <= '1' when (rst = '0' and conv_idle = '0' and r_done = '0') else '0';

    -- [Iter2 v1] Added: Bitmask cache lookup & continuous BRAM read address drive
    s_cur_word_addr   <= std_logic_vector(r_input_addr(INPUT_ADDR_WIDTH-1 downto 5));
    s_cur_bit_idx     <= to_integer(unsigned(r_input_addr(4 downto 0)));
    s_mask_hit        <= '1' when (r_mask_valid = '1' and r_cached_word_addr = s_cur_word_addr) else '0';
    s_cur_bit_nonzero <= r_mask_word(s_cur_bit_idx);

    MASK_rd_en   <= s_active and skip_enable;
    MASK_rd_addr <= s_cur_word_addr;

    -- [Iter2 v1] Changed: Emit MAC beat if dense mode, or if mask hit & (non-zero or TLAST)
    s_emit_valid <= s_active when (skip_enable = '0') else
                    (s_active and s_mask_hit and (s_cur_bit_nonzero or s_is_tlast));

    M_AXIS_TVALID            <= s_emit_valid;
    M_AXIS_TDATA_input_addr  <= std_logic_vector(r_input_addr);
    M_AXIS_TDATA_filter_addr <= std_logic_vector(r_filter_addr);
    M_AXIS_TLAST             <= s_is_tlast;

    skipped_steps  <= std_logic_vector(r_skipped_steps);
    executed_steps <= std_logic_vector(r_executed_steps);

    process(clk)
        variable v_rem_fw       : integer range 0 to 4095;
        variable v_rem_word     : integer range 1 to 32;
        variable v_max_jump     : integer range 0 to 5;
        variable v_skip_cnt     : integer range 0 to 5;
        variable v_bit_pos      : integer range 0 to 31;
        variable v_base_skip    : unsigned(31 downto 0);
        variable v_base_exec    : unsigned(31 downto 0);
    begin
        if rising_edge(clk) then
            if (rst = '1') then
                r_fw               <= (others => '0');
                r_fh               <= (others => '0');
                r_fc               <= (others => '0');
                r_ow               <= (others => '0');
                r_oh               <= (others => '0');
                r_input_addr       <= (others => '0');
                r_filter_addr      <= (others => '0');
                r_done             <= '0';
                r_mask_word        <= (others => '1');
                r_cached_word_addr <= (others => '0');
                r_mask_valid       <= '0';
                r_fetch_wait       <= '0';
                r_prev_idle        <= '1';
                r_skipped_steps    <= (others => '0');
                r_executed_steps   <= (others => '0');
            else
                r_prev_idle <= conv_idle;

                if (conv_idle = '1') then
                    -- Keep counters intact while idle so SW can read 0x50/0x54 after completion
                    r_fw               <= (others => '0');
                    r_fh               <= (others => '0');
                    r_fc               <= (others => '0');
                    r_ow               <= (others => '0');
                    r_oh               <= (others => '0');
                    r_input_addr       <= (others => '0');
                    r_filter_addr      <= (others => '0');
                    r_done             <= '0';
                    r_mask_valid       <= '0';
                    r_fetch_wait       <= '0';
                else
                    -- [Iter2 v1] Added: Reset counters cleanly on start of a new pass (conv_idle falling edge)
                    if (r_prev_idle = '1') then
                        v_base_skip := (others => '0');
                        v_base_exec := (others => '0');
                        r_skipped_steps  <= (others => '0');
                        r_executed_steps <= (others => '0');
                    else
                        v_base_skip := r_skipped_steps;
                        v_base_exec := r_executed_steps;
                    end if;

                    if (s_active = '1') then
                        if (skip_enable = '1' and s_mask_hit = '0') then
                            -- [Iter2 v1] Added: 2-cycle synchronous BRAM fetch on 32-bit mask word miss
                            if (r_fetch_wait = '0') then
                                r_fetch_wait <= '1';
                            else
                                r_mask_word        <= MASK_rd_dout;
                                r_cached_word_addr <= s_cur_word_addr;
                                r_mask_valid       <= '1';
                                r_fetch_wait       <= '0';
                            end if;

                        elsif (skip_enable = '1' and s_cur_bit_nonzero = '0' and s_is_tlast = '0') then
                            -- [Iter2 v1] Added: Priority-encoder multi-step zero skip (up to 5 pixels / cycle)
                            v_rem_fw   := to_integer(unsigned(filter_w) - r_fw);
                            if (s_fh_last = '1' and s_fc_last = '1') then
                                -- Reserve final TLAST element so MAC always flushes bias
                                v_rem_fw := v_rem_fw - 1;
                            end if;
                            v_rem_word := 32 - s_cur_bit_idx;

                            v_max_jump := 5;
                            if (v_rem_fw < v_max_jump) then
                                v_max_jump := v_rem_fw;
                            end if;
                            if (v_rem_word < v_max_jump) then
                                v_max_jump := v_rem_word;
                            end if;

                            v_skip_cnt := 0;
                            for d in 0 to 4 loop
                                if (d < v_max_jump and v_skip_cnt = d) then
                                    v_bit_pos := s_cur_bit_idx + d;
                                    if (r_mask_word(v_bit_pos) = '0') then
                                        v_skip_cnt := v_skip_cnt + 1;
                                    end if;
                                end if;
                            end loop;

                            r_skipped_steps <= v_base_skip + to_unsigned(v_skip_cnt, 32);

                            if (r_fw + to_unsigned(v_skip_cnt, DIM_WIDTH) = unsigned(filter_w)) then
                                -- Entire remaining filter row is zero: jump directly to next row / channel
                                r_fw          <= (others => '0');
                                r_filter_addr <= r_filter_addr + to_unsigned(v_skip_cnt, FILTER_ADDR_WIDTH);
                                if (s_fh_last = '0') then
                                    r_fh         <= r_fh + 1;
                                    r_input_addr <= r_input_addr + to_signed(v_skip_cnt - 1, INPUT_ADDR_WIDTH) + signed(input_end_diff_fw);
                                else
                                    r_fh         <= (others => '0');
                                    r_fc         <= r_fc + 1;
                                    r_input_addr <= r_input_addr + to_signed(v_skip_cnt - 1, INPUT_ADDR_WIDTH) + signed(input_end_diff_fh);
                                end if;
                            else
                                -- Jump forward within current filter row
                                r_fw          <= r_fw + to_unsigned(v_skip_cnt, DIM_WIDTH);
                                r_input_addr  <= r_input_addr + to_signed(v_skip_cnt, INPUT_ADDR_WIDTH);
                                r_filter_addr <= r_filter_addr + to_unsigned(v_skip_cnt, FILTER_ADDR_WIDTH);
                            end if;

                        elsif (s_emit_valid = '1' and M_AXIS_TREADY = '1') then
                            -- Normal MAC beat emitted (dense mode, non-zero pixel, or TLAST flush)
                            r_executed_steps <= v_base_exec + 1;

                            if (s_fw_last = '0') then
                                r_fw          <= r_fw + 1;
                                r_input_addr  <= r_input_addr + 1;
                                r_filter_addr <= r_filter_addr + 1;
                            elsif (s_fh_last = '0') then
                                r_fw          <= (others => '0');
                                r_fh          <= r_fh + 1;
                                r_input_addr  <= r_input_addr + signed(input_end_diff_fw);
                                r_filter_addr <= r_filter_addr + 1;
                            elsif (s_fc_last = '0') then
                                r_fw          <= (others => '0');
                                r_fh          <= (others => '0');
                                r_fc          <= r_fc + 1;
                                r_input_addr  <= r_input_addr + signed(input_end_diff_fh);
                                r_filter_addr <= r_filter_addr + 1;
                            else
                                r_fw          <= (others => '0');
                                r_fh          <= (others => '0');
                                r_fc          <= (others => '0');
                                r_filter_addr <= (others => '0');

                                if (s_ow_last = '0') then
                                    r_ow         <= r_ow + 1;
                                    r_input_addr <= r_input_addr + signed(input_end_diff_fc);
                                elsif (s_oh_last = '0') then
                                    r_ow         <= (others => '0');
                                    r_oh         <= r_oh + 1;
                                    r_input_addr <= r_input_addr + signed(input_end_diff_ow);
                                else
                                    r_done <= '1';
                                end if;
                            end if;
                        end if;
                    end if;
                end if;
            end if;
        end if;
    end process;

end Behavioral;
