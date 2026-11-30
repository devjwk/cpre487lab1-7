-------------------------------------------------------------------------
-- variable_mac.vhd
-- 2-Stage Pipelined Spatial Accumulation Variable-Precision AXI-Stream MAC
-- (EPDNN 7.4, p. 160)
--
-- Reuses a 4x4 array of 16 identical 2-bit x 2-bit sub-multipliers:
--   Stage 1: Decode mode & compute all 16 2-bit x 2-bit sub-products (registered)
--   Stage 2: Spatial shift-and-add reduction tree + 32-bit accumulation
--
-- Modes on SD_AXIS_TDATA[17:16]:
--   "10" (8-bit): 1 MAC/cycle  (all 16 sub-multipliers combined via shifts)
--   "01" (4-bit): 2 MACs/cycle (two 2x2 sub-arrays in parallel)
--   "00" (2-bit): 4 MACs/cycle (four diagonal sub-multipliers in parallel)
-------------------------------------------------------------------------

library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity variable_mac is
    port (
        ACLK           : in  std_logic;
        ARESETN        : in  std_logic;

        -- AXIS slave data interface (32-bit directly from AXI-Stream FIFO)
        SD_AXIS_TREADY : out std_logic;
        SD_AXIS_TDATA  : in  std_logic_vector(31 downto 0);
        SD_AXIS_TLAST  : in  std_logic;
        SD_AXIS_TUSER  : in  std_logic;
        SD_AXIS_TVALID : in  std_logic;
        SD_AXIS_TID    : in  std_logic_vector(7 downto 0);

        -- AXIS master accumulate result interface
        MO_AXIS_TVALID : out std_logic;
        MO_AXIS_TDATA  : out std_logic_vector(31 downto 0);
        MO_AXIS_TLAST  : out std_logic;
        MO_AXIS_TREADY : in  std_logic;
        MO_AXIS_TID    : out std_logic_vector(7 downto 0)
    );

attribute SIGIS : string;
attribute SIGIS of ACLK : signal is "Clk";

end variable_mac;

architecture behavioral of variable_mac is
    type chunk_grid_t is array (0 to 3, 0 to 3) of signed(2 downto 0);
    type prod_grid_t  is array (0 to 3, 0 to 3) of signed(5 downto 0);

    -- Stage 1 combinational inputs to the 16 sub-multipliers
    signal w_in         : chunk_grid_t;
    signal a_in         : chunk_grid_t;

    -- Stage 1 -> Stage 2 pipeline registers
    signal sub_prod_reg : prod_grid_t := (others => (others => (others => '0')));
    signal s1_mode      : std_logic_vector(1 downto 0) := (others => '0');
    signal s1_valid     : std_logic := '0';
    signal s1_last      : std_logic := '0';
    signal s1_user      : std_logic := '0';
    signal s1_bias      : std_logic_vector(15 downto 0) := (others => '0');
    signal s1_tid       : std_logic_vector(7 downto 0) := (others => '0');

    -- Stage 2 combinational spatial reduction sum
    signal spatial_sum  : signed(31 downto 0);

    -- Accumulator and output registers
    signal acc          : signed(31 downto 0) := (others => '0');
    signal mo_valid     : std_logic := '0';
    signal mo_data      : std_logic_vector(31 downto 0) := (others => '0');
    signal mo_tid       : std_logic_vector(7 downto 0) := (others => '0');
    signal stall        : std_logic;

    function ext2(bits : std_logic_vector(1 downto 0); is_signed : std_logic) return signed is
    begin
        if is_signed = '1' then
            return signed(bits(1) & bits);
        else
            return signed('0' & bits);
        end if;
    end function;
begin

    stall          <= '1' when (mo_valid = '1' and MO_AXIS_TREADY = '0') else '0';
    SD_AXIS_TREADY <= not stall;
    MO_AXIS_TVALID <= mo_valid;
    MO_AXIS_TLAST  <= mo_valid;
    MO_AXIS_TDATA  <= mo_data;
    MO_AXIS_TID    <= mo_tid;

    -- Stage 1 comb: Route 2-bit chunks to the 16 shared 2-bit x 2-bit sub-multipliers
    process (SD_AXIS_TDATA)
        variable mode_bits : std_logic_vector(1 downto 0);
        variable w8, a8    : std_logic_vector(7 downto 0);
    begin
        mode_bits := SD_AXIS_TDATA(17 downto 16);
        w8        := SD_AXIS_TDATA(15 downto 8);
        a8        := SD_AXIS_TDATA(7 downto 0);

        for i in 0 to 3 loop
            for j in 0 to 3 loop
                w_in(i, j) <= (others => '0');
                a_in(i, j) <= (others => '0');
            end loop;
        end loop;

        case mode_bits is
            when "00" => -- 4 parallel 2-bit x 2-bit MACs on diagonal (0,0)..(3,3)
                w_in(0, 0) <= ext2(SD_AXIS_TDATA(3 downto 2),   '1');
                a_in(0, 0) <= ext2(SD_AXIS_TDATA(1 downto 0),   '1');
                w_in(1, 1) <= ext2(SD_AXIS_TDATA(7 downto 6),   '1');
                a_in(1, 1) <= ext2(SD_AXIS_TDATA(5 downto 4),   '1');
                w_in(2, 2) <= ext2(SD_AXIS_TDATA(11 downto 10), '1');
                a_in(2, 2) <= ext2(SD_AXIS_TDATA(9 downto 8),   '1');
                w_in(3, 3) <= ext2(SD_AXIS_TDATA(15 downto 14), '1');
                a_in(3, 3) <= ext2(SD_AXIS_TDATA(13 downto 12), '1');

            when "01" => -- 2 parallel 4-bit x 4-bit MACs: (0..1,0..1) and (2..3,2..3)
                for i in 0 to 1 loop
                    for j in 0 to 1 loop
                        if i = 1 then w_in(i, j) <= ext2(SD_AXIS_TDATA(7 downto 6), '1');
                        else          w_in(i, j) <= ext2(SD_AXIS_TDATA(5 downto 4), '0'); end if;
                        if j = 1 then a_in(i, j) <= ext2(SD_AXIS_TDATA(3 downto 2), '1');
                        else          a_in(i, j) <= ext2(SD_AXIS_TDATA(1 downto 0), '0'); end if;

                        if i = 1 then w_in(i + 2, j + 2) <= ext2(SD_AXIS_TDATA(15 downto 14), '1');
                        else          w_in(i + 2, j + 2) <= ext2(SD_AXIS_TDATA(13 downto 12), '0'); end if;
                        if j = 1 then a_in(i + 2, j + 2) <= ext2(SD_AXIS_TDATA(11 downto 10), '1');
                        else          a_in(i + 2, j + 2) <= ext2(SD_AXIS_TDATA(9 downto 8),   '0'); end if;
                    end loop;
                end loop;

            when others => -- "10": 1 8-bit x 8-bit MAC using all 16 sub-multipliers
                for i in 0 to 3 loop
                    for j in 0 to 3 loop
                        if i = 3 then w_in(i, j) <= ext2(w8(7 downto 6), '1');
                        else          w_in(i, j) <= ext2(w8(2*i + 1 downto 2*i), '0'); end if;
                        if j = 3 then a_in(i, j) <= ext2(a8(7 downto 6), '1');
                        else          a_in(i, j) <= ext2(a8(2*j + 1 downto 2*j), '0'); end if;
                    end loop;
                end loop;
        end case;
    end process;

    -- Stage 2 comb: Spatial shift-and-add reduction from registered sub-products
    process (sub_prod_reg, s1_mode)
        variable total : signed(31 downto 0);
    begin
        total := (others => '0');

        case s1_mode is
            when "00" => -- 4x 2-bit
                total := resize(sub_prod_reg(0, 0), 32)
                       + resize(sub_prod_reg(1, 1), 32)
                       + resize(sub_prod_reg(2, 2), 32)
                       + resize(sub_prod_reg(3, 3), 32);

            when "01" => -- 2x 4-bit
                for i in 0 to 1 loop
                    for j in 0 to 1 loop
                        total := total
                               + shift_left(resize(sub_prod_reg(i, j), 32), 2 * (i + j))
                               + shift_left(resize(sub_prod_reg(i + 2, j + 2), 32), 2 * (i + j));
                    end loop;
                end loop;

            when others => -- 1x 8-bit
                for i in 0 to 3 loop
                    for j in 0 to 3 loop
                        total := total + shift_left(resize(sub_prod_reg(i, j), 32), 2 * (i + j));
                    end loop;
                end loop;
        end case;

        spatial_sum <= total;
    end process;

    -- 2-stage pipeline register & accumulation process
    process (ACLK) is
        variable next_acc : signed(31 downto 0);
    begin
        if rising_edge(ACLK) then
            if ARESETN = '0' then
                s1_valid <= '0';
                s1_last  <= '0';
                s1_user  <= '0';
                s1_mode  <= (others => '0');
                s1_bias  <= (others => '0');
                s1_tid   <= (others => '0');
                sub_prod_reg <= (others => (others => (others => '0')));
                acc      <= (others => '0');
                mo_valid <= '0';
                mo_data  <= (others => '0');
                mo_tid   <= (others => '0');
            elsif stall = '0' then
                -- Clear previous output once accepted
                if mo_valid = '1' then
                    mo_valid <= '0';
                end if;

                -- Stage 1: Register 16 sub-products and control signals
                s1_valid <= SD_AXIS_TVALID;
                if SD_AXIS_TVALID = '1' then
                    s1_mode <= SD_AXIS_TDATA(17 downto 16);
                    s1_last <= SD_AXIS_TLAST;
                    s1_user <= SD_AXIS_TUSER;
                    s1_bias <= SD_AXIS_TDATA(15 downto 0);
                    s1_tid  <= SD_AXIS_TID;
                    for i in 0 to 3 loop
                        for j in 0 to 3 loop
                            sub_prod_reg(i, j) <= w_in(i, j) * a_in(i, j);
                        end loop;
                    end loop;
                end if;

                -- Stage 2: Accumulate spatial reduction sum and output on TLAST
                if s1_valid = '1' then
                    if s1_user = '1' then
                        next_acc := resize(signed(s1_bias), 32);
                    else
                        next_acc := acc + spatial_sum;
                    end if;

                    if s1_last = '1' then
                        mo_data  <= std_logic_vector(next_acc);
                        mo_tid   <= s1_tid;
                        mo_valid <= '1';
                        acc      <= (others => '0');
                    else
                        acc <= next_acc;
                    end if;
                end if;
            end if;
        end if;
    end process;

end architecture behavioral;
