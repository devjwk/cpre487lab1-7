----------------------------------------------------------------------------------
-- [Iter5 v4] Self-Checking Testbench for 64 KB Compressed-BRAM Integration
-- Tests a 2-layer mini CNN pipeline inside conv_accelerator:
--   Layer 1 (Conv1-style): 8x8x2 -> 6x6x8 (2 passes of 4 channels, 36 pixels/ch
--            aligned to 64 = 2x32-pixel blocks, ~70% ReLU zeros, q_zero = -128).
--            Runs ONCE in Dense mode (compress_wr_en=0) and ONCE in Compressed
--            mode (compress_wr_en=1) into a 64 KB Bank 1!
--   Layer 2 (Conv2-style): 6x6x8 -> 4x4x4 (3x3x8 kernel, 1 pass of 4 channels).
--            Runs Dense-on-Dense, Dense-on-Compressed (skip=0, comp_rd=1), and
--            Sparse-on-Compressed (skip=1, comp_rd=1) and asserts 100% BIT-EXACT
--            byte equality across all 64 output bytes!
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_v4_compressed is
end tb_v4_compressed;

architecture Behavioral of tb_v4_compressed is
    constant DIM_WIDTH              : integer := 12;
    constant INPUT_ADDR_WIDTH       : integer := 17;
    constant FILTER_ADDR_WIDTH      : integer := 11;
    constant OUTPUT_ADDR_WIDTH      : integer := 17;
    constant INPUT_BRAM_ADDR_WIDTH  : integer := 15;
    constant FILTER_BRAM_ADDR_WIDTH : integer := 9;
    constant OUTPUT_BRAM_ADDR_WIDTH : integer := 12;
    constant BRAM_DATA_WIDTH        : integer := 32;
    constant MAC_DATA_WIDTH         : integer := 8;
    constant MAC_OUTPUT_DATA_WIDTH  : integer := 32;

    signal clk : std_logic := '0';
    signal rst : std_logic := '1';
    signal conv_idle     : std_logic := '1';
    signal conv_complete : std_logic;

    signal max_pooling : std_logic := '0';
    signal relu        : std_logic := '1';
    signal filter_w, filter_h, filter_c, output_w, output_h : std_logic_vector(DIM_WIDTH-1 downto 0) := (others => '0');
    signal input_end_diff_fw, input_end_diff_fh, input_end_diff_fc, input_end_diff_ow : std_logic_vector(INPUT_ADDR_WIDTH-1 downto 0) := (others => '0');
    signal output_elements_per_channel, output_initial_offset : std_logic_vector(OUTPUT_ADDR_WIDTH-1 downto 0) := (others => '0');
    signal mac0_bias, mac1_bias, mac2_bias, mac3_bias : std_logic_vector(31 downto 0) := (others => '0');
    signal q_scale : std_logic_vector(31 downto 0) := x"10000000"; -- >> 4
    signal q_zero  : std_logic_vector(7 downto 0)  := std_logic_vector(to_signed(-128, 8));

    signal swap_activations : std_logic := '0';
    signal in_zero_point    : std_logic_vector(7 downto 0) := (others => '0');
    signal skip_enable      : std_logic := '0';
    signal compress_wr_en   : std_logic := '0';
    signal compress_rd_en   : std_logic := '0';
    signal skipped_steps    : std_logic_vector(31 downto 0);
    signal executed_steps   : std_logic_vector(31 downto 0);

    -- Ping-pong 64 KB activation BRAMs (16,384 x 32-bit words each!)
    type bram_t is array (0 to 16383) of std_logic_vector(31 downto 0);
    signal bank0 : bram_t := (others => (others => '0'));
    signal bank1 : bram_t := (others => (others => '0'));

    type flt_bram_t is array (0 to 511) of std_logic_vector(31 downto 0);
    signal flt0, flt1, flt2, flt3 : flt_bram_t := (others => (others => '0'));

    signal BRAM_INPUT_addr, BRAM_INPUT_din, BRAM_INPUT_dout : std_logic_vector(31 downto 0) := (others => '0');
    signal BRAM_INPUT_en, BRAM_INPUT_rst, BRAM_INPUT_clk : std_logic;
    signal BRAM_INPUT_we : std_logic_vector(3 downto 0);

    signal BRAM_OUTPUT_addr, BRAM_OUTPUT_din, BRAM_OUTPUT_dout : std_logic_vector(31 downto 0) := (others => '0');
    signal BRAM_OUTPUT_en, BRAM_OUTPUT_rst, BRAM_OUTPUT_clk : std_logic;
    signal BRAM_OUTPUT_we : std_logic_vector(3 downto 0);

    signal BRAM_FILTER0_addr, BRAM_FILTER0_din, BRAM_FILTER0_dout : std_logic_vector(31 downto 0) := (others => '0');
    signal BRAM_FILTER1_addr, BRAM_FILTER1_din, BRAM_FILTER1_dout : std_logic_vector(31 downto 0) := (others => '0');
    signal BRAM_FILTER2_addr, BRAM_FILTER2_din, BRAM_FILTER2_dout : std_logic_vector(31 downto 0) := (others => '0');
    signal BRAM_FILTER3_addr, BRAM_FILTER3_din, BRAM_FILTER3_dout : std_logic_vector(31 downto 0) := (others => '0');
    signal BRAM_FILTER0_en, BRAM_FILTER1_en, BRAM_FILTER2_en, BRAM_FILTER3_en : std_logic;
    signal BRAM_FILTER0_we, BRAM_FILTER1_we, BRAM_FILTER2_we, BRAM_FILTER3_we : std_logic_vector(3 downto 0);
    signal BRAM_FILTER0_rst, BRAM_FILTER1_rst, BRAM_FILTER2_rst, BRAM_FILTER3_rst : std_logic;
    signal BRAM_FILTER0_clk, BRAM_FILTER1_clk, BRAM_FILTER2_clk, BRAM_FILTER3_clk : std_logic;

    signal tb_load_en   : std_logic := '0';
    signal tb_load_bank : std_logic := '0';
    signal tb_load_addr : integer := 0;
    signal tb_load_data : std_logic_vector(31 downto 0) := (others => '0');
begin

    clk <= not clk after 5 ns;

    dut: entity work.conv_accelerator
        generic map(
            DIM_WIDTH => DIM_WIDTH,
            INPUT_ADDR_WIDTH => INPUT_ADDR_WIDTH,
            FILTER_ADDR_WIDTH => FILTER_ADDR_WIDTH,
            OUTPUT_ADDR_WIDTH => OUTPUT_ADDR_WIDTH,
            INPUT_BRAM_ADDR_WIDTH => INPUT_BRAM_ADDR_WIDTH,
            FILTER_BRAM_ADDR_WIDTH => FILTER_BRAM_ADDR_WIDTH,
            OUTPUT_BRAM_ADDR_WIDTH => OUTPUT_BRAM_ADDR_WIDTH,
            BRAM_DATA_WIDTH => BRAM_DATA_WIDTH,
            MAC_DATA_WIDTH => MAC_DATA_WIDTH,
            MAC_OUTPUT_DATA_WIDTH => MAC_OUTPUT_DATA_WIDTH
        )
        port map(
            max_pooling => max_pooling, relu => relu,
            filter_w => filter_w, filter_h => filter_h, filter_c => filter_c,
            output_w => output_w, output_h => output_h,
            input_end_diff_fw => input_end_diff_fw, input_end_diff_fh => input_end_diff_fh,
            input_end_diff_fc => input_end_diff_fc, input_end_diff_ow => input_end_diff_ow,
            output_elements_per_channel => output_elements_per_channel,
            output_initial_offset => output_initial_offset,
            mac0_bias => mac0_bias, mac1_bias => mac1_bias, mac2_bias => mac2_bias, mac3_bias => mac3_bias,
            q_scale => q_scale, q_zero => q_zero,
            swap_activations => swap_activations, in_zero_point => in_zero_point,
            skip_enable => skip_enable, compress_wr_en => compress_wr_en, compress_rd_en => compress_rd_en,
            skipped_steps => skipped_steps, executed_steps => executed_steps,
            BRAM_INPUT_addr => BRAM_INPUT_addr, BRAM_INPUT_din => BRAM_INPUT_din, BRAM_INPUT_dout => BRAM_INPUT_dout,
            BRAM_INPUT_en => BRAM_INPUT_en, BRAM_INPUT_we => BRAM_INPUT_we, BRAM_INPUT_rst => BRAM_INPUT_rst, BRAM_INPUT_clk => BRAM_INPUT_clk,
            BRAM_FILTER0_addr => BRAM_FILTER0_addr, BRAM_FILTER0_din => BRAM_FILTER0_din, BRAM_FILTER0_dout => BRAM_FILTER0_dout,
            BRAM_FILTER0_en => BRAM_FILTER0_en, BRAM_FILTER0_we => BRAM_FILTER0_we, BRAM_FILTER0_rst => BRAM_FILTER0_rst, BRAM_FILTER0_clk => BRAM_FILTER0_clk,
            BRAM_FILTER1_addr => BRAM_FILTER1_addr, BRAM_FILTER1_din => BRAM_FILTER1_din, BRAM_FILTER1_dout => BRAM_FILTER1_dout,
            BRAM_FILTER1_en => BRAM_FILTER1_en, BRAM_FILTER1_we => BRAM_FILTER1_we, BRAM_FILTER1_rst => BRAM_FILTER1_rst, BRAM_FILTER1_clk => BRAM_FILTER1_clk,
            BRAM_FILTER2_addr => BRAM_FILTER2_addr, BRAM_FILTER2_din => BRAM_FILTER2_din, BRAM_FILTER2_dout => BRAM_FILTER2_dout,
            BRAM_FILTER2_en => BRAM_FILTER2_en, BRAM_FILTER2_we => BRAM_FILTER2_we, BRAM_FILTER2_rst => BRAM_FILTER2_rst, BRAM_FILTER2_clk => BRAM_FILTER2_clk,
            BRAM_FILTER3_addr => BRAM_FILTER3_addr, BRAM_FILTER3_din => BRAM_FILTER3_din, BRAM_FILTER3_dout => BRAM_FILTER3_dout,
            BRAM_FILTER3_en => BRAM_FILTER3_en, BRAM_FILTER3_we => BRAM_FILTER3_we, BRAM_FILTER3_rst => BRAM_FILTER3_rst, BRAM_FILTER3_clk => BRAM_FILTER3_clk,
            BRAM_OUTPUT_addr => BRAM_OUTPUT_addr, BRAM_OUTPUT_din => BRAM_OUTPUT_din, BRAM_OUTPUT_dout => BRAM_OUTPUT_dout,
            BRAM_OUTPUT_en => BRAM_OUTPUT_en, BRAM_OUTPUT_we => BRAM_OUTPUT_we, BRAM_OUTPUT_rst => BRAM_OUTPUT_rst, BRAM_OUTPUT_clk => BRAM_OUTPUT_clk,
            TEST_s_index_gen_m_axis_tready => open, TEST_s_index_gen_m_axis_tdata_input_addr => open,
            TEST_s_index_gen_m_axis_tdata_filter_addr => open, TEST_s_index_gen_m_axis_tlast => open, TEST_s_index_gen_m_axis_tvalid => open,
            TEST_s_mac0_s_axis_tready => open, TEST_s_mac0_s_axis_tdata => open, TEST_s_mac0_s_axis_tlast => open, TEST_s_mac0_s_axis_tvalid => open,
            TEST_s_mac1_s_axis_tready => open, TEST_s_mac1_s_axis_tdata => open, TEST_s_mac1_s_axis_tlast => open, TEST_s_mac1_s_axis_tvalid => open,
            TEST_s_mac2_s_axis_tready => open, TEST_s_mac2_s_axis_tdata => open, TEST_s_mac2_s_axis_tlast => open, TEST_s_mac2_s_axis_tvalid => open,
            TEST_s_mac3_s_axis_tready => open, TEST_s_mac3_s_axis_tdata => open, TEST_s_mac3_s_axis_tlast => open, TEST_s_mac3_s_axis_tvalid => open,
            TEST_s_mac0_m_axis_tready => open, TEST_s_mac0_m_axis_tdata => open, TEST_s_mac0_m_axis_tlast => open, TEST_s_mac0_m_axis_tvalid => open,
            TEST_s_mac1_m_axis_tready => open, TEST_s_mac1_m_axis_tdata => open, TEST_s_mac1_m_axis_tlast => open, TEST_s_mac1_m_axis_tvalid => open,
            TEST_s_mac2_m_axis_tready => open, TEST_s_mac2_m_axis_tdata => open, TEST_s_mac2_m_axis_tlast => open, TEST_s_mac2_m_axis_tvalid => open,
            TEST_s_mac3_m_axis_tready => open, TEST_s_mac3_m_axis_tdata => open, TEST_s_mac3_m_axis_tlast => open, TEST_s_mac3_m_axis_tvalid => open,
            TEST_s_out_combiner_m_axis_tready => open, TEST_s_out_combiner_m_axis_tdata => open, TEST_s_out_combiner_m_axis_tlast => open,
            TEST_s_out_combiner_m_axis_tid => open, TEST_s_out_combiner_m_axis_tvalid => open,
            TEST_s_dequantization_m_axis_tready => open, TEST_s_dequantization_m_axis_tdata => open, TEST_s_dequantization_m_axis_tlast => open,
            TEST_s_dequantization_m_axis_tid => open, TEST_s_dequantization_m_axis_tvalid => open,
            conv_complete => conv_complete, conv_idle => conv_idle, rst => rst, clk => clk
        );

    -- Ping-pong BRAM model (byte-write enabled, 64 KB per bank)
    process(clk)
        variable v_in_w, v_out_w : integer;
        variable v_word : std_logic_vector(31 downto 0);
    begin
        if rising_edge(clk) then
            if (tb_load_en = '1') then
                if (tb_load_bank = '0') then bank0(tb_load_addr) <= tb_load_data;
                else bank1(tb_load_addr) <= tb_load_data; end if;
            end if;
            if (BRAM_INPUT_en = '1') then
                v_in_w := to_integer(unsigned(BRAM_INPUT_addr(15 downto 2)));
                if (swap_activations = '0') then BRAM_INPUT_dout <= bank0(v_in_w);
                else BRAM_INPUT_dout <= bank1(v_in_w); end if;
            end if;
            if (BRAM_OUTPUT_en = '1') then
                v_out_w := to_integer(unsigned(BRAM_OUTPUT_addr(15 downto 2)));
                if (swap_activations = '0') then v_word := bank1(v_out_w);
                else v_word := bank0(v_out_w); end if;
                for b in 0 to 3 loop
                    if (BRAM_OUTPUT_we(b) = '1') then
                        v_word((b+1)*8-1 downto b*8) := BRAM_OUTPUT_din((b+1)*8-1 downto b*8);
                    end if;
                end loop;
                if (BRAM_OUTPUT_we /= "0000") then
                    if (swap_activations = '0') then bank1(v_out_w) <= v_word;
                    else bank0(v_out_w) <= v_word; end if;
                end if;
                BRAM_OUTPUT_dout <= v_word;
            end if;
            if (BRAM_FILTER0_en = '1') then BRAM_FILTER0_dout <= flt0(to_integer(unsigned(BRAM_FILTER0_addr(10 downto 2)))); end if;
            if (BRAM_FILTER1_en = '1') then BRAM_FILTER1_dout <= flt1(to_integer(unsigned(BRAM_FILTER1_addr(10 downto 2)))); end if;
            if (BRAM_FILTER2_en = '1') then BRAM_FILTER2_dout <= flt2(to_integer(unsigned(BRAM_FILTER2_addr(10 downto 2)))); end if;
            if (BRAM_FILTER3_en = '1') then BRAM_FILTER3_dout <= flt3(to_integer(unsigned(BRAM_FILTER3_addr(10 downto 2)))); end if;
        end if;
    end process;

    stim: process
        type out64_t is array (0 to 15) of std_logic_vector(31 downto 0);
        variable ref_dense_out, comp_dense_out, comp_sparse_out : out64_t;
        variable mismatches : integer := 0;

        procedure run_pass is
        begin
            wait until rising_edge(clk);
            conv_idle <= '0';
            wait until conv_complete = '1';
            wait until rising_edge(clk);
            conv_idle <= '1';
            wait for 40 ns;
        end procedure;

        procedure load_initial_bank0 is
            variable b0, b1, b2, b3 : std_logic_vector(7 downto 0);
        begin
            -- 8x8x2 = 128 bytes = 32 words of mixed positive/negative int8 values
            for w in 0 to 31 loop
                b0 := std_logic_vector(to_signed(((w*17 + 3) mod 15) - 7, 8));
                b1 := std_logic_vector(to_signed(((w*23 + 5) mod 15) - 9, 8));
                b2 := std_logic_vector(to_signed(((w*11 + 1) mod 15) - 8, 8));
                b3 := std_logic_vector(to_signed(((w*29 + 7) mod 15) - 10, 8));
                tb_load_en <= '1'; tb_load_bank <= '0'; tb_load_addr <= w;
                tb_load_data <= b3 & b2 & b1 & b0;
                wait until rising_edge(clk);
            end loop;
            tb_load_en <= '0';
            wait until rising_edge(clk);
        end procedure;

        procedure run_2layer(use_comp : std_logic; use_skip : std_logic) is
        begin
            -- Clear filters with deterministic signed weights
            for w in 0 to 31 loop
                flt0(w) <= x"01FE02FF";
                flt1(w) <= x"FF02FE01";
                flt2(w) <= x"02FF01FE";
                flt3(w) <= x"FE01FF02";
            end loop;
            load_initial_bank0;

            -- LAYER 1: 8x8x2 -> 6x6x8 (3x3x2 kernel, 2 passes of 4 channels, ReLU, q_zero=-128)
            swap_activations <= '0';
            in_zero_point <= (others => '0');
            skip_enable <= '0';
            compress_wr_en <= use_comp;
            compress_rd_en <= '0';
            max_pooling <= '0'; relu <= '1';
            filter_w <= std_logic_vector(to_unsigned(3, DIM_WIDTH));
            filter_h <= std_logic_vector(to_unsigned(3, DIM_WIDTH));
            filter_c <= std_logic_vector(to_unsigned(2, DIM_WIDTH));
            output_w <= std_logic_vector(to_unsigned(6, DIM_WIDTH));
            output_h <= std_logic_vector(to_unsigned(6, DIM_WIDTH));
            -- IW=8, IH=8, FC=2, FW=3, FH=3
            input_end_diff_fw <= std_logic_vector(to_signed(1 - 3 + 8, INPUT_ADDR_WIDTH));               -- 6
            input_end_diff_fh <= std_logic_vector(to_signed(6 - 24 + 64, INPUT_ADDR_WIDTH));             -- 46
            input_end_diff_fc <= std_logic_vector(to_signed(46 - 128 + 1, INPUT_ADDR_WIDTH));            -- -81
            input_end_diff_ow <= std_logic_vector(to_signed(-81 + 2, INPUT_ADDR_WIDTH));                 -- -79
            q_scale <= x"40000000"; -- >> 2
            q_zero  <= std_logic_vector(to_signed(-128, 8));
            -- Negative biases create ~70% ReLU zeros!
            mac0_bias <= std_logic_vector(to_signed(-12, 32));
            mac1_bias <= std_logic_vector(to_signed(-18, 32));
            mac2_bias <= std_logic_vector(to_signed(-10, 32));
            mac3_bias <= std_logic_vector(to_signed(-20, 32));

            if (use_comp = '1') then
                output_elements_per_channel <= std_logic_vector(to_unsigned(64, OUTPUT_ADDR_WIDTH)); -- aligned to 32!
            else
                output_elements_per_channel <= std_logic_vector(to_unsigned(36, OUTPUT_ADDR_WIDTH));
            end if;

            -- Pass 0 (channels 0..3)
            output_initial_offset <= (others => '0');
            run_pass;
            -- Pass 1 (channels 4..7)
            if (use_comp = '1') then
                output_initial_offset <= std_logic_vector(to_unsigned(4 * 64, OUTPUT_ADDR_WIDTH));
            else
                output_initial_offset <= std_logic_vector(to_unsigned(4 * 36, OUTPUT_ADDR_WIDTH));
            end if;
            mac0_bias <= std_logic_vector(to_signed(-15, 32));
            mac1_bias <= std_logic_vector(to_signed(-8, 32));
            mac2_bias <= std_logic_vector(to_signed(-22, 32));
            mac3_bias <= std_logic_vector(to_signed(-14, 32));
            run_pass;

            -- LAYER 2: 6x6x8 -> 4x4x4 (3x3x8 kernel, 1 pass of 4 channels, reads Bank 1 -> writes Bank 0)
            swap_activations <= '1';
            in_zero_point <= std_logic_vector(to_signed(-128, 8));
            skip_enable <= use_skip;
            compress_wr_en <= '0';
            compress_rd_en <= use_comp;
            max_pooling <= '0'; relu <= '1';
            filter_w <= std_logic_vector(to_unsigned(3, DIM_WIDTH));
            filter_h <= std_logic_vector(to_unsigned(3, DIM_WIDTH));
            filter_c <= std_logic_vector(to_unsigned(8, DIM_WIDTH));
            output_w <= std_logic_vector(to_unsigned(4, DIM_WIDTH));
            output_h <= std_logic_vector(to_unsigned(4, DIM_WIDTH));
            -- IW=6, IH=6, FC=8, FW=3, FH=3, stride = 64 if comp else 36
            input_end_diff_fw <= std_logic_vector(to_signed(1 - 3 + 6, INPUT_ADDR_WIDTH)); -- 4
            if (use_comp = '1') then
                input_end_diff_fh <= std_logic_vector(to_signed(4 - 18 + 64, INPUT_ADDR_WIDTH));          -- 50
                input_end_diff_fc <= std_logic_vector(to_signed(50 - (64 * 8) + 1, INPUT_ADDR_WIDTH));    -- -461
                input_end_diff_ow <= std_logic_vector(to_signed(-461 + 2, INPUT_ADDR_WIDTH));             -- -459
            else
                input_end_diff_fh <= std_logic_vector(to_signed(4 - 18 + 36, INPUT_ADDR_WIDTH));          -- 22
                input_end_diff_fc <= std_logic_vector(to_signed(22 - (36 * 8) + 1, INPUT_ADDR_WIDTH));    -- -265
                input_end_diff_ow <= std_logic_vector(to_signed(-265 + 2, INPUT_ADDR_WIDTH));             -- -263
            end if;
            output_elements_per_channel <= std_logic_vector(to_unsigned(16, OUTPUT_ADDR_WIDTH));
            output_initial_offset <= (others => '0');
            mac0_bias <= std_logic_vector(to_signed(5, 32));
            mac1_bias <= std_logic_vector(to_signed(10, 32));
            mac2_bias <= std_logic_vector(to_signed(0, 32));
            mac3_bias <= std_logic_vector(to_signed(8, 32));
            run_pass;
        end procedure;
    begin
        rst <= '1';
        wait for 50 ns;
        rst <= '0';
        wait for 20 ns;

        -- 1) Reference: Dense-on-Dense
        run_2layer('0', '0');
        for w in 0 to 15 loop ref_dense_out(w) := bank0(w); end loop;

        -- 2) Compressed BRAM + Dense Read (tests force_zero + popcount!)
        run_2layer('1', '0');
        for w in 0 to 15 loop comp_dense_out(w) := bank0(w); end loop;

        -- 3) Compressed BRAM + Sparse Zero-Skipping (full v4!)
        run_2layer('1', '1');
        for w in 0 to 15 loop comp_sparse_out(w) := bank0(w); end loop;

        report "v4 Sparse-on-Compressed: skipped_steps=" & integer'image(to_integer(unsigned(skipped_steps))) &
               ", executed_steps=" & integer'image(to_integer(unsigned(executed_steps)));

        for w in 0 to 15 loop
            if (comp_dense_out(w) /= ref_dense_out(w)) then
                report "MISMATCH (Comp+Dense) word " & integer'image(w) severity error;
                mismatches := mismatches + 1;
            end if;
            if (comp_sparse_out(w) /= ref_dense_out(w)) then
                report "MISMATCH (Comp+Sparse) word " & integer'image(w) severity error;
                mismatches := mismatches + 1;
            end if;
        end loop;

        assert mismatches = 0
            report "TB_V4_COMPRESSED FAILED with " & integer'image(mismatches) & " word mismatches!"
            severity failure;

        report "=== TB_V4_COMPRESSED ALL PASS (100% BIT-EXACT ON 64 KB COMPRESSED BRAM!) ===";
        std.env.stop;
        wait;
    end process;

end Behavioral;
