----------------------------------------------------------------------------------
-- [Iter5 v4] O(1) Compressed-BRAM Address Translator (1-Stage AXI-Stream Pipeline)
-- Sits between index_gen and mac_stream_provider so index_gen's 75 MHz critical
-- path is untouched. When compress_rd_en = '1', translates dense_addr -> packed_addr:
--   packed_addr = block_offset[dense_addr >> 5] + popcount(mask & ((1 << bit) - 1))
-- Also emits M_AXIS_TDATA_force_zero = '1' if mask(bit) = '0' (handles all-zero
-- TLAST windows and Dense-mode reads on compressed BRAM bit-exact!).
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity compress_addr_translator is
    generic(
        INPUT_ADDR_WIDTH  : integer := 17;
        FILTER_ADDR_WIDTH : integer := 11;
        OFFSET_WIDTH      : integer := 16
    );
    port(
        clk            : in  std_logic;
        rst            : in  std_logic;
        compress_rd_en : in  std_logic;

        -- Prefetched mask word & block base offset aligned with S_AXIS_TDATA_input_addr
        mask_word      : in  std_logic_vector(31 downto 0);
        block_offset   : in  std_logic_vector(OFFSET_WIDTH-1 downto 0);

        -- Slave AXI-Stream from index_gen
        S_AXIS_TREADY            : out std_logic;
        S_AXIS_TDATA_input_addr  : in  std_logic_vector(INPUT_ADDR_WIDTH-1 downto 0);
        S_AXIS_TDATA_filter_addr : in  std_logic_vector(FILTER_ADDR_WIDTH-1 downto 0);
        S_AXIS_TLAST             : in  std_logic;
        S_AXIS_TVALID            : in  std_logic;

        -- Master AXI-Stream to mac_stream_provider
        M_AXIS_TREADY            : in  std_logic;
        M_AXIS_TDATA_input_addr  : out std_logic_vector(INPUT_ADDR_WIDTH-1 downto 0);
        M_AXIS_TDATA_filter_addr : out std_logic_vector(FILTER_ADDR_WIDTH-1 downto 0);
        M_AXIS_TDATA_force_zero  : out std_logic;
        M_AXIS_TLAST             : out std_logic;
        M_AXIS_TVALID            : out std_logic
    );
end compress_addr_translator;

architecture Behavioral of compress_addr_translator is
    signal r_valid      : std_logic := '0';
    signal r_last       : std_logic := '0';
    signal r_force_zero : std_logic := '0';
    signal r_in_addr    : std_logic_vector(INPUT_ADDR_WIDTH-1 downto 0) := (others => '0');
    signal r_flt_addr   : std_logic_vector(FILTER_ADDR_WIDTH-1 downto 0) := (others => '0');

    signal s_ready      : std_logic;

    -- Balanced 32-bit masked popcount: counts '1' bits strictly below bit_idx
    function masked_popcount32(m : std_logic_vector(31 downto 0); bit_idx : unsigned(4 downto 0)) return unsigned is
        variable v_idx  : integer;
        variable v_mask : std_logic_vector(31 downto 0);
        variable c0, c1, c2, c3 : unsigned(3 downto 0);
        variable v_sum  : unsigned(5 downto 0);
    begin
        v_idx := to_integer(bit_idx);
        for i in 0 to 31 loop
            if (i < v_idx) then
                v_mask(i) := m(i);
            else
                v_mask(i) := '0';
            end if;
        end loop;

        -- 4 parallel 8-bit popcounts -> shallow adder tree (~3 LUT levels)
        c0 := (others => '0');
        c1 := (others => '0');
        c2 := (others => '0');
        c3 := (others => '0');
        for i in 0 to 7 loop
            if v_mask(i) = '1' then      c0 := c0 + 1; end if;
            if v_mask(8 + i) = '1' then  c1 := c1 + 1; end if;
            if v_mask(16 + i) = '1' then c2 := c2 + 1; end if;
            if v_mask(24 + i) = '1' then c3 := c3 + 1; end if;
        end loop;

        v_sum := resize(c0, 6) + resize(c1, 6) + resize(c2, 6) + resize(c3, 6);
        return v_sum;
    end function;
begin

    s_ready <= (not r_valid) or M_AXIS_TREADY;
    S_AXIS_TREADY <= s_ready;

    M_AXIS_TVALID            <= r_valid;
    M_AXIS_TLAST             <= r_last;
    M_AXIS_TDATA_force_zero  <= r_force_zero;
    M_AXIS_TDATA_input_addr  <= r_in_addr;
    M_AXIS_TDATA_filter_addr <= r_flt_addr;

    process(clk)
        variable v_bit_idx     : unsigned(4 downto 0);
        variable v_pop         : unsigned(5 downto 0);
        variable v_packed_addr : unsigned(INPUT_ADDR_WIDTH-1 downto 0);
    begin
        if rising_edge(clk) then
            if (rst = '1') then
                r_valid      <= '0';
                r_last       <= '0';
                r_force_zero <= '0';
                r_in_addr    <= (others => '0');
                r_flt_addr   <= (others => '0');
            elsif (s_ready = '1') then
                r_valid    <= S_AXIS_TVALID;
                r_last     <= S_AXIS_TLAST;
                r_flt_addr <= S_AXIS_TDATA_filter_addr;

                if (compress_rd_en = '1') then
                    v_bit_idx := unsigned(S_AXIS_TDATA_input_addr(4 downto 0));
                    v_pop     := masked_popcount32(mask_word, v_bit_idx);
                    v_packed_addr := resize(unsigned(block_offset), INPUT_ADDR_WIDTH) + resize(v_pop, INPUT_ADDR_WIDTH);
                    r_in_addr    <= std_logic_vector(v_packed_addr);
                    r_force_zero <= not mask_word(to_integer(v_bit_idx));
                else
                    r_in_addr    <= S_AXIS_TDATA_input_addr;
                    r_force_zero <= '0';
                end if;
            end if;
        end if;
    end process;

end Behavioral;
