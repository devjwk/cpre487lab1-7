-------------------------------------------------------------------------
-- variable_mac.vhd
-- Spatial Accumulation Variable-Precision AXI-Stream MAC (EPDNN 7.4, p. 160)
-- Reuses a 4x4 array of 16 identical 2-bit x 2-bit sub-multipliers in 1 cycle:
--   mode = "10" (8-bit): 1 MAC/cycle  (all 16 sub-multipliers combined via shifts)
--   mode = "01" (4-bit): 2 MACs/cycle (two 2x2 sub-arrays in parallel)
--   mode = "00" (2-bit): 4 MACs/cycle (four diagonal 2x2 sub-multipliers in parallel)
--
-- Input word format on 32-bit SD_AXIS_TDATA:
--   bits [17:16] : mode  ("00" = 4x 2-bit, "01" = 2x 4-bit, "10" = 1x 8-bit)
--   bits [15:0]  : packed signed (w, a) pairs:
--     8-bit: w=[15:8], a=[7:0]
--     4-bit: pair1=(w=[15:12], a=[11:8]), pair0=(w=[7:4], a=[3:0])
--     2-bit: pair3=(w=[15:14], a=[13:12]), pair2=(w=[11:10], a=[9:8]),
--            pair1=(w=[7:6], a=[5:4]),     pair0=(w=[3:2], a=[1:0])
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
    type STATE_TYPE is (WAIT_FOR_VALUES, SEND_RESULT);
    signal state   : STATE_TYPE := WAIT_FOR_VALUES;
    signal acc     : signed(31 downto 0) := (others => '0');
    signal tid_reg : std_logic_vector(7 downto 0) := (others => '0');

    -- 4x4 grid of 2-bit sub-multiplier inputs (extended to 3-bit signed: MSB chunk signed, lower unsigned)
    type chunk_grid_t is array (0 to 3, 0 to 3) of signed(2 downto 0);
    type prod_grid_t  is array (0 to 3, 0 to 3) of signed(5 downto 0);

    signal w_in        : chunk_grid_t;
    signal a_in        : chunk_grid_t;
    signal sub_prod    : prod_grid_t;
    signal spatial_sum : signed(31 downto 0);

    function ext2(bits : std_logic_vector(1 downto 0); is_signed : std_logic) return signed is
    begin
        if is_signed = '1' then
            return signed(bits(1) & bits);
        else
            return signed('0' & bits);
        end if;
    end function;
begin

    SD_AXIS_TREADY <= '1' when state = WAIT_FOR_VALUES else '0';
    MO_AXIS_TVALID <= '1' when state = SEND_RESULT else '0';
    MO_AXIS_TLAST  <= '1' when state = SEND_RESULT else '0';
    MO_AXIS_TDATA  <= std_logic_vector(acc);
    MO_AXIS_TID    <= tid_reg;

    -- 1. Route 2-bit chunks to the 16 shared 2-bit x 2-bit sub-multipliers based on runtime mode
    process (SD_AXIS_TDATA)
        variable mode_bits : std_logic_vector(1 downto 0);
        variable w8, a8    : std_logic_vector(7 downto 0);
    begin
        mode_bits := SD_AXIS_TDATA(17 downto 16);
        w8        := SD_AXIS_TDATA(15 downto 8);
        a8        := SD_AXIS_TDATA(7 downto 0);

        -- Default all sub-multiplier inputs to 0
        for i in 0 to 3 loop
            for j in 0 to 3 loop
                w_in(i, j) <= (others => '0');
                a_in(i, j) <= (others => '0');
            end loop;
        end loop;

        case mode_bits is
            when "00" => -- 4 parallel 2-bit x 2-bit MACs on diagonal sub-multipliers (0,0)..(3,3)
                w_in(0, 0) <= ext2(SD_AXIS_TDATA(3 downto 2),   '1');
                a_in(0, 0) <= ext2(SD_AXIS_TDATA(1 downto 0),   '1');
                w_in(1, 1) <= ext2(SD_AXIS_TDATA(7 downto 6),   '1');
                a_in(1, 1) <= ext2(SD_AXIS_TDATA(5 downto 4),   '1');
                w_in(2, 2) <= ext2(SD_AXIS_TDATA(11 downto 10), '1');
                a_in(2, 2) <= ext2(SD_AXIS_TDATA(9 downto 8),   '1');
                w_in(3, 3) <= ext2(SD_AXIS_TDATA(15 downto 14), '1');
                a_in(3, 3) <= ext2(SD_AXIS_TDATA(13 downto 12), '1');

            when "01" => -- 2 parallel 4-bit x 4-bit MACs: (0..1, 0..1) for pair0, (2..3, 2..3) for pair1
                for i in 0 to 1 loop
                    for j in 0 to 1 loop
                        -- pair0: w=[7:4], a=[3:0]
                        if i = 1 then w_in(i, j) <= ext2(SD_AXIS_TDATA(7 downto 6), '1');
                        else          w_in(i, j) <= ext2(SD_AXIS_TDATA(5 downto 4), '0'); end if;
                        if j = 1 then a_in(i, j) <= ext2(SD_AXIS_TDATA(3 downto 2), '1');
                        else          a_in(i, j) <= ext2(SD_AXIS_TDATA(1 downto 0), '0'); end if;

                        -- pair1: w=[15:12], a=[11:8]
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

    -- 2. Shared 4x4 array of 16 2-bit x 2-bit sub-multipliers
    gen_i : for i in 0 to 3 generate
        gen_j : for j in 0 to 3 generate
            sub_prod(i, j) <= w_in(i, j) * a_in(i, j);
        end generate;
    end generate;

    -- 3. Spatial shift-and-add reduction tree
    process (sub_prod, SD_AXIS_TDATA)
        variable mode_bits : std_logic_vector(1 downto 0);
        variable total     : signed(31 downto 0);
    begin
        mode_bits := SD_AXIS_TDATA(17 downto 16);
        total     := (others => '0');

        case mode_bits is
            when "00" => -- 4x 2-bit: no shift needed
                total := resize(sub_prod(0, 0), 32)
                       + resize(sub_prod(1, 1), 32)
                       + resize(sub_prod(2, 2), 32)
                       + resize(sub_prod(3, 3), 32);

            when "01" => -- 2x 4-bit: shift by 2*(i+j) within each 2x2 group
                for i in 0 to 1 loop
                    for j in 0 to 1 loop
                        total := total
                               + shift_left(resize(sub_prod(i, j), 32), 2 * (i + j))
                               + shift_left(resize(sub_prod(i + 2, j + 2), 32), 2 * (i + j));
                    end loop;
                end loop;

            when others => -- 1x 8-bit: shift by 2*(i+j) across full 4x4 grid
                for i in 0 to 3 loop
                    for j in 0 to 3 loop
                        total := total + shift_left(resize(sub_prod(i, j), 32), 2 * (i + j));
                    end loop;
                end loop;
        end case;

        spatial_sum <= total;
    end process;

    -- 4. 2-state AXI-Stream FSM (same structure as staged_mac)
    process (ACLK) is
    begin
        if rising_edge(ACLK) then
            if ARESETN = '0' then
                state   <= WAIT_FOR_VALUES;
                acc     <= (others => '0');
                tid_reg <= (others => '0');
            else
                case state is
                    when WAIT_FOR_VALUES =>
                        if SD_AXIS_TVALID = '1' then
                            tid_reg <= SD_AXIS_TID;
                            if SD_AXIS_TUSER = '1' then
                                acc <= resize(signed(SD_AXIS_TDATA(15 downto 0)), 32);
                            else
                                acc <= acc + spatial_sum;
                            end if;
                            if SD_AXIS_TLAST = '1' then
                                state <= SEND_RESULT;
                            end if;
                        end if;

                    when SEND_RESULT =>
                        if MO_AXIS_TREADY = '1' then
                            acc   <= (others => '0');
                            state <= WAIT_FOR_VALUES;
                        end if;

                    when others =>
                        state <= WAIT_FOR_VALUES;
                end case;
            end if;
        end if;
    end process;

end architecture behavioral;
