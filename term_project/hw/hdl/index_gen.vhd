----------------------------------------------------------------------------------
-- Input & Filter Index Generator
--
-- Gregory Ling, 2024
-- Implemented for CprE 487/587 Lab 7
-- [Iter2 v1] Extended with 0-Cycle Prefetched 1-bit Bitmask Zero-Skipping & HW Counters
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

        -- [Iter2 v1] Added: Zero-skipping enable, 0-cycle prefetched Bitmask BRAM read port, HW counters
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

    signal s_fw_last  : std_logic;
    signal s_fh_last  : std_logic;
    signal s_fc_last  : std_logic;
    signal s_ow_last  : std_logic;
    signal s_oh_last  : std_logic;
    signal s_is_tlast : std_logic;
    signal s_active   : std_logic;

    -- [Iter2 v1] Added: Combinational next-state & 0-cycle Bitmask prefetch signals
    signal s_cur_bit_idx     : integer range 0 to 31;
    signal s_cur_bit_nonzero : std_logic;
    signal s_emit_valid      : std_logic;
    signal s_do_skip         : std_logic;
    signal s_skip_cnt        : integer range 0 to 5;

    signal s_next_fw          : unsigned(DIM_WIDTH-1 downto 0);
    signal s_next_fh          : unsigned(DIM_WIDTH-1 downto 0);
    signal s_next_fc          : unsigned(DIM_WIDTH-1 downto 0);
    signal s_next_ow          : unsigned(DIM_WIDTH-1 downto 0);
    signal s_next_oh          : unsigned(DIM_WIDTH-1 downto 0);
    signal s_next_input_addr  : signed(INPUT_ADDR_WIDTH-1 downto 0);
    signal s_next_filter_addr : unsigned(FILTER_ADDR_WIDTH-1 downto 0);
    signal s_next_done        : std_logic;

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

    -- [Iter2 v1] Added: MASK_rd_dout already holds current word via 0-cycle next-address prefetch
    s_cur_bit_idx     <= to_integer(unsigned(r_input_addr(4 downto 0)));
    s_cur_bit_nonzero <= MASK_rd_dout(s_cur_bit_idx);

    s_do_skip    <= '1' when (s_active = '1' and skip_enable = '1' and s_cur_bit_nonzero = '0' and s_is_tlast = '0') else '0';
    s_emit_valid <= s_active when (skip_enable = '0') else
                    (s_active and (s_cur_bit_nonzero or s_is_tlast));

    M_AXIS_TVALID            <= s_emit_valid;
    M_AXIS_TDATA_input_addr  <= std_logic_vector(r_input_addr);
    M_AXIS_TDATA_filter_addr <= std_logic_vector(r_filter_addr);
    M_AXIS_TLAST             <= s_is_tlast;

    skipped_steps  <= std_logic_vector(r_skipped_steps);
    executed_steps <= std_logic_vector(r_executed_steps);

    -- [Iter2 v1] Added: Combinational next-address calculation + priority-encoder multi-step skip
    -- Driving MASK_rd_addr from s_next_input_addr eliminates all BRAM row-change miss stalls (0-cycle prefetch!)
    process(r_fw, r_fh, r_fc, r_ow, r_oh, r_input_addr, r_filter_addr, r_done,
            filter_w, input_end_diff_fw, input_end_diff_fh, input_end_diff_fc, input_end_diff_ow,
            s_fw_last, s_fh_last, s_fc_last, s_ow_last, s_oh_last,
            s_cur_bit_idx, MASK_rd_dout, s_do_skip, s_emit_valid, M_AXIS_TREADY, conv_idle, rst)
        variable v_rem_fw   : integer range 0 to 4095;
        variable v_rem_word : integer range 1 to 32;
        variable v_max_jump : integer range 0 to 5;
        variable v_skip_cnt : integer range 0 to 5;
        variable v_bit_pos  : integer range 0 to 31;
    begin
        -- Default: hold current state
        s_next_fw          <= r_fw;
        s_next_fh          <= r_fh;
        s_next_fc          <= r_fc;
        s_next_ow          <= r_ow;
        s_next_oh          <= r_oh;
        s_next_input_addr  <= r_input_addr;
        s_next_filter_addr <= r_filter_addr;
        s_next_done        <= r_done;
        s_skip_cnt         <= 0;

        if (rst = '1' or conv_idle = '1') then
            -- Pre-fetch word 0 continuously while idle so cycle 0 of next pass hits immediately
            s_next_fw          <= (others => '0');
            s_next_fh          <= (others => '0');
            s_next_fc          <= (others => '0');
            s_next_ow          <= (others => '0');
            s_next_oh          <= (others => '0');
            s_next_input_addr  <= (others => '0');
            s_next_filter_addr <= (others => '0');
            s_next_done        <= '0';
        elsif (s_do_skip = '1') then
            -- Priority-encoder skip up to 5 contiguous zeros in current filter row & 32-bit word
            v_rem_fw := to_integer(unsigned(filter_w) - r_fw);
            if (s_fh_last = '1' and s_fc_last = '1') then
                v_rem_fw := v_rem_fw - 1; -- Reserve final TLAST element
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
                    if (MASK_rd_dout(v_bit_pos) = '0') then
                        v_skip_cnt := v_skip_cnt + 1;
                    end if;
                end if;
            end loop;

            s_skip_cnt <= v_skip_cnt;

            if (r_fw + to_unsigned(v_skip_cnt, DIM_WIDTH) = unsigned(filter_w)) then
                s_next_fw          <= (others => '0');
                s_next_filter_addr <= r_filter_addr + to_unsigned(v_skip_cnt, FILTER_ADDR_WIDTH);
                if (s_fh_last = '0') then
                    s_next_fh         <= r_fh + 1;
                    s_next_input_addr <= r_input_addr + to_signed(v_skip_cnt - 1, INPUT_ADDR_WIDTH) + signed(input_end_diff_fw);
                else
                    s_next_fh         <= (others => '0');
                    s_next_fc         <= r_fc + 1;
                    s_next_input_addr <= r_input_addr + to_signed(v_skip_cnt - 1, INPUT_ADDR_WIDTH) + signed(input_end_diff_fh);
                end if;
            else
                s_next_fw          <= r_fw + to_unsigned(v_skip_cnt, DIM_WIDTH);
                s_next_input_addr  <= r_input_addr + to_signed(v_skip_cnt, INPUT_ADDR_WIDTH);
                s_next_filter_addr <= r_filter_addr + to_unsigned(v_skip_cnt, FILTER_ADDR_WIDTH);
            end if;

        elsif (s_emit_valid = '1' and M_AXIS_TREADY = '1') then
            if (s_fw_last = '0') then
                s_next_fw          <= r_fw + 1;
                s_next_input_addr  <= r_input_addr + 1;
                s_next_filter_addr <= r_filter_addr + 1;
            elsif (s_fh_last = '0') then
                s_next_fw          <= (others => '0');
                s_next_fh          <= r_fh + 1;
                s_next_input_addr  <= r_input_addr + signed(input_end_diff_fw);
                s_next_filter_addr <= r_filter_addr + 1;
            elsif (s_fc_last = '0') then
                s_next_fw          <= (others => '0');
                s_next_fh          <= (others => '0');
                s_next_fc          <= r_fc + 1;
                s_next_input_addr  <= r_input_addr + signed(input_end_diff_fh);
                s_next_filter_addr <= r_filter_addr + 1;
            else
                s_next_fw          <= (others => '0');
                s_next_fh          <= (others => '0');
                s_next_fc          <= (others => '0');
                s_next_filter_addr <= (others => '0');

                if (s_ow_last = '0') then
                    s_next_ow         <= r_ow + 1;
                    s_next_input_addr <= r_input_addr + signed(input_end_diff_fc);
                elsif (s_oh_last = '0') then
                    s_next_ow         <= (others => '0');
                    s_next_oh         <= r_oh + 1;
                    s_next_input_addr <= r_input_addr + signed(input_end_diff_ow);
                else
                    s_next_done <= '1';
                end if;
            end if;
        end if;
    end process;

    -- [Iter2 v1] Added: Continuous 0-cycle prefetch of next cycle's 32-bit bitmask word
    MASK_rd_en   <= not rst;
    MASK_rd_addr <= std_logic_vector(s_next_input_addr(INPUT_ADDR_WIDTH-1 downto 5));

    process(clk)
        variable v_base_skip : unsigned(31 downto 0);
        variable v_base_exec : unsigned(31 downto 0);
    begin
        if rising_edge(clk) then
            if (rst = '1') then
                r_fw             <= (others => '0');
                r_fh             <= (others => '0');
                r_fc             <= (others => '0');
                r_ow             <= (others => '0');
                r_oh             <= (others => '0');
                r_input_addr     <= (others => '0');
                r_filter_addr    <= (others => '0');
                r_done           <= '0';
                r_prev_idle      <= '1';
                r_skipped_steps  <= (others => '0');
                r_executed_steps <= (others => '0');
            else
                r_prev_idle   <= conv_idle;
                r_fw          <= s_next_fw;
                r_fh          <= s_next_fh;
                r_fc          <= s_next_fc;
                r_ow          <= s_next_ow;
                r_oh          <= s_next_oh;
                r_input_addr  <= s_next_input_addr;
                r_filter_addr <= s_next_filter_addr;
                r_done        <= s_next_done;

                if (conv_idle = '0') then
                    if (r_prev_idle = '1') then
                        v_base_skip := (others => '0');
                        v_base_exec := (others => '0');
                        r_skipped_steps  <= (others => '0');
                        r_executed_steps <= (others => '0');
                    else
                        v_base_skip := r_skipped_steps;
                        v_base_exec := r_executed_steps;
                    end if;

                    if (s_do_skip = '1') then
                        r_skipped_steps <= v_base_skip + to_unsigned(s_skip_cnt, 32);
                    elsif (s_emit_valid = '1' and M_AXIS_TREADY = '1') then
                        r_executed_steps <= v_base_exec + 1;
                    end if;
                end if;
            end if;
        end if;
    end process;

end Behavioral;
