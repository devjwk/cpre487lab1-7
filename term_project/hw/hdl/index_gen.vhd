----------------------------------------------------------------------------------
-- Input & Filter Index Generator
--
-- Gregory Ling, 2024
-- Implemented for CprE 487/587 Lab 7
-- [Iter2 v1] Extended with 0-Cycle Prefetched 1-bit Bitmask Zero-Skipping & HW Counters
-- [Iter3 v2] Timing Diet: pre-computed max/stride regs + parallel row-base address
--            calculation + flat 5-bit priority encoder (breaks 27-level critical path)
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

    -- [Iter3 v2] Added: Pre-computed boundary & row-stride registers (latched while conv_idle='1')
    -- Eliminates 12-bit +1 adders in comparators and 2-stage serial address addition on row jumps
    signal r_fw_max       : unsigned(DIM_WIDTH-1 downto 0);
    signal r_fh_max       : unsigned(DIM_WIDTH-1 downto 0);
    signal r_fc_max       : unsigned(DIM_WIDTH-1 downto 0);
    signal r_ow_max       : unsigned(DIM_WIDTH-1 downto 0);
    signal r_oh_max       : unsigned(DIM_WIDTH-1 downto 0);
    signal r_row_base     : signed(INPUT_ADDR_WIDTH-1 downto 0);
    signal r_row_stride   : signed(INPUT_ADDR_WIDTH-1 downto 0); -- (filter_w - 1) + input_end_diff_fw
    signal r_slice_stride : signed(INPUT_ADDR_WIDTH-1 downto 0); -- (filter_w - 1) + input_end_diff_fh

    -- [Iter3 v2] Added: Pre-computed parallel candidate next-row / next-slice addresses
    signal s_addr_next_row   : signed(INPUT_ADDR_WIDTH-1 downto 0);
    signal s_addr_next_slice : signed(INPUT_ADDR_WIDTH-1 downto 0);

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
    signal s_next_row_base    : signed(INPUT_ADDR_WIDTH-1 downto 0);
    signal s_next_filter_addr : unsigned(FILTER_ADDR_WIDTH-1 downto 0);
    signal s_next_done        : std_logic;

    -- [Iter2 v1] Added: Per-pass HW performance counters (cleared on conv_idle falling edge)
    signal r_prev_idle        : std_logic;
    signal r_skipped_steps    : unsigned(31 downto 0);
    signal r_executed_steps   : unsigned(31 downto 0);

begin

    -- [Iter3 v2] Changed: Direct equality against pre-computed *_max registers (no +1 adders!)
    s_fw_last  <= '1' when (r_fw = r_fw_max) else '0';
    s_fh_last  <= '1' when (r_fh = r_fh_max) else '0';
    s_fc_last  <= '1' when (r_fc = r_fc_max) else '0';
    s_ow_last  <= '1' when (r_ow = r_ow_max) else '0';
    s_oh_last  <= '1' when (r_oh = r_oh_max) else '0';
    s_is_tlast <= s_fw_last and s_fh_last and s_fc_last;

    s_active <= '1' when (rst = '0' and conv_idle = '0' and r_done = '0') else '0';

    -- [Iter3 v2] Added: Compute next-row & next-slice addresses in parallel with skip priority logic
    s_addr_next_row   <= r_row_base + r_row_stride;
    s_addr_next_slice <= r_row_base + r_slice_stride;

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

    -- [Iter3 v2] Changed: Flat 5-bit priority encoder + parallel candidate address mux
    process(r_fw, r_fh, r_fc, r_ow, r_oh, r_input_addr, r_row_base, r_filter_addr, r_done,
            r_fw_max, s_addr_next_row, s_addr_next_slice,
            input_end_diff_fc, input_end_diff_ow,
            s_fw_last, s_fh_last, s_fc_last, s_ow_last, s_oh_last,
            s_cur_bit_idx, MASK_rd_dout, s_do_skip, s_emit_valid, M_AXIS_TREADY, conv_idle, rst)
        variable v_fw_diff   : unsigned(DIM_WIDTH-1 downto 0);
        variable v_rem_fw    : integer range 1 to 6;
        variable v_max_jump  : integer range 1 to 5;
        variable v_skip_cnt  : integer range 1 to 5;
        variable v_z1, v_z2, v_z3, v_z4 : std_logic;
    begin
        -- Default: hold current state
        s_next_fw          <= r_fw;
        s_next_fh          <= r_fh;
        s_next_fc          <= r_fc;
        s_next_ow          <= r_ow;
        s_next_oh          <= r_oh;
        s_next_input_addr  <= r_input_addr;
        s_next_row_base    <= r_row_base;
        s_next_filter_addr <= r_filter_addr;
        s_next_done        <= r_done;
        s_skip_cnt         <= 0;

        if (rst = '1' or conv_idle = '1') then
            s_next_fw          <= (others => '0');
            s_next_fh          <= (others => '0');
            s_next_fc          <= (others => '0');
            s_next_ow          <= (others => '0');
            s_next_oh          <= (others => '0');
            s_next_input_addr  <= (others => '0');
            s_next_row_base    <= (others => '0');
            s_next_filter_addr <= (others => '0');
            s_next_done        <= '0';

        elsif (s_do_skip = '1') then
            -- Clamp remaining steps in current row to [1..6] using small 3-bit comparison
            v_fw_diff := r_fw_max - r_fw;
            if (v_fw_diff >= 5) then
                v_rem_fw := 6;
            else
                v_rem_fw := to_integer(v_fw_diff(2 downto 0)) + 1;
            end if;

            if (s_fh_last = '1' and s_fc_last = '1') then
                -- Reserve final TLAST element in last row of last channel
                if (v_rem_fw > 1) then
                    v_max_jump := v_rem_fw - 1;
                else
                    v_max_jump := 1;
                end if;
            else
                if (v_rem_fw > 5) then
                    v_max_jump := 5;
                else
                    v_max_jump := v_rem_fw;
                end if;
            end if;

            -- Parallel check of bits b+1 .. b+4 within current 32-bit word
            if (v_max_jump > 1 and s_cur_bit_idx < 31 and MASK_rd_dout(s_cur_bit_idx + 1) = '0') then
                v_z1 := '1';
            else
                v_z1 := '0';
            end if;
            if (v_max_jump > 2 and s_cur_bit_idx < 30 and MASK_rd_dout(s_cur_bit_idx + 2) = '0') then
                v_z2 := '1';
            else
                v_z2 := '0';
            end if;
            if (v_max_jump > 3 and s_cur_bit_idx < 29 and MASK_rd_dout(s_cur_bit_idx + 3) = '0') then
                v_z3 := '1';
            else
                v_z3 := '0';
            end if;
            if (v_max_jump > 4 and s_cur_bit_idx < 28 and MASK_rd_dout(s_cur_bit_idx + 4) = '0') then
                v_z4 := '1';
            else
                v_z4 := '0';
            end if;

            -- Flat priority encoder (2 LUT levels instead of serial loop)
            if (v_z1 = '0') then
                v_skip_cnt := 1;
            elsif (v_z2 = '0') then
                v_skip_cnt := 2;
            elsif (v_z3 = '0') then
                v_skip_cnt := 3;
            elsif (v_z4 = '0') then
                v_skip_cnt := 4;
            else
                v_skip_cnt := 5;
            end if;

            s_skip_cnt         <= v_skip_cnt;
            s_next_filter_addr <= r_filter_addr + to_unsigned(v_skip_cnt, FILTER_ADDR_WIDTH);

            if (v_skip_cnt = v_rem_fw) then
                -- Entire remaining filter row is zero: select pre-computed parallel address!
                s_next_fw <= (others => '0');
                if (s_fh_last = '0') then
                    s_next_fh         <= r_fh + 1;
                    s_next_input_addr <= s_addr_next_row;
                    s_next_row_base   <= s_addr_next_row;
                else
                    s_next_fh         <= (others => '0');
                    s_next_fc         <= r_fc + 1;
                    s_next_input_addr <= s_addr_next_slice;
                    s_next_row_base   <= s_addr_next_slice;
                end if;
            else
                -- Jump forward within current filter row (single small addition)
                s_next_fw         <= r_fw + to_unsigned(v_skip_cnt, DIM_WIDTH);
                s_next_input_addr <= r_input_addr + to_signed(v_skip_cnt, INPUT_ADDR_WIDTH);
            end if;

        elsif (s_emit_valid = '1' and M_AXIS_TREADY = '1') then
            if (s_fw_last = '0') then
                s_next_fw          <= r_fw + 1;
                s_next_input_addr  <= r_input_addr + 1;
                s_next_filter_addr <= r_filter_addr + 1;
            elsif (s_fh_last = '0') then
                s_next_fw          <= (others => '0');
                s_next_fh          <= r_fh + 1;
                s_next_input_addr  <= s_addr_next_row;
                s_next_row_base    <= s_addr_next_row;
                s_next_filter_addr <= r_filter_addr + 1;
            elsif (s_fc_last = '0') then
                s_next_fw          <= (others => '0');
                s_next_fh          <= (others => '0');
                s_next_fc          <= r_fc + 1;
                s_next_input_addr  <= s_addr_next_slice;
                s_next_row_base    <= s_addr_next_slice;
                s_next_filter_addr <= r_filter_addr + 1;
            else
                s_next_fw          <= (others => '0');
                s_next_fh          <= (others => '0');
                s_next_fc          <= (others => '0');
                s_next_filter_addr <= (others => '0');

                if (s_ow_last = '0') then
                    s_next_ow         <= r_ow + 1;
                    s_next_input_addr <= r_input_addr + signed(input_end_diff_fc);
                    s_next_row_base   <= r_input_addr + signed(input_end_diff_fc);
                elsif (s_oh_last = '0') then
                    s_next_ow         <= (others => '0');
                    s_next_oh         <= r_oh + 1;
                    s_next_input_addr <= r_input_addr + signed(input_end_diff_ow);
                    s_next_row_base   <= r_input_addr + signed(input_end_diff_ow);
                else
                    s_next_done <= '1';
                end if;
            end if;
        end if;
    end process;

    -- Continuous 0-cycle prefetch of next cycle's 32-bit bitmask word
    MASK_rd_en   <= not rst;
    MASK_rd_addr <= std_logic_vector(s_next_input_addr(INPUT_ADDR_WIDTH-1 downto 5));

    process(clk)
        variable v_base_skip : unsigned(31 downto 0);
        variable v_base_exec : unsigned(31 downto 0);
        variable v_fw_m1     : unsigned(DIM_WIDTH-1 downto 0);
    begin
        if rising_edge(clk) then
            if (rst = '1') then
                r_fw             <= (others => '0');
                r_fh             <= (others => '0');
                r_fc             <= (others => '0');
                r_ow             <= (others => '0');
                r_oh             <= (others => '0');
                r_input_addr     <= (others => '0');
                r_row_base       <= (others => '0');
                r_filter_addr    <= (others => '0');
                r_done           <= '0';
                r_fw_max         <= (others => '0');
                r_fh_max         <= (others => '0');
                r_fc_max         <= (others => '0');
                r_ow_max         <= (others => '0');
                r_oh_max         <= (others => '0');
                r_row_stride     <= (others => '0');
                r_slice_stride   <= (others => '0');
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
                r_row_base    <= s_next_row_base;
                r_filter_addr <= s_next_filter_addr;
                r_done        <= s_next_done;

                if (conv_idle = '1') then
                    -- [Iter3 v2] Added: Latch pre-computed max indices & row/slice strides while idle
                    v_fw_m1        := unsigned(filter_w) - 1;
                    r_fw_max       <= v_fw_m1;
                    r_fh_max       <= unsigned(filter_h) - 1;
                    r_fc_max       <= unsigned(filter_c) - 1;
                    r_ow_max       <= unsigned(output_w) - 1;
                    r_oh_max       <= unsigned(output_h) - 1;
                    r_row_stride   <= signed(input_end_diff_fw) + signed(resize(v_fw_m1, INPUT_ADDR_WIDTH));
                    r_slice_stride <= signed(input_end_diff_fh) + signed(resize(v_fw_m1, INPUT_ADDR_WIDTH));
                else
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
