-------------------------------------------------------------------------
-- variable_mac.vhd
-- Bit-Serial Variable-Precision AXI-Stream MAC Unit (EPDNN 7.4, p. 160)
-- Supports runtime-selectable 2-bit, 4-bit, and 8-bit signed MAC using
-- a single shared bit-serial shift-add/sub datapath (no multiplier muxing).
--
-- Input word format on 32-bit SD_AXIS_TDATA:
--   bits [17:16] : mode  ("00" = 2-bit, "01" = 4-bit, "10" = 8-bit)
--   bits [15:8]  : weight (signed, LSB-aligned to selected bit-width)
--   bits [7:0]   : activation (signed, LSB-aligned to selected bit-width)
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
    type STATE_TYPE is (WAIT_FOR_VALUES, COMPUTE, SEND_RESULT);
    signal state      : STATE_TYPE := WAIT_FOR_VALUES;

    signal acc        : signed(31 downto 0) := (others => '0');
    signal tid_reg    : std_logic_vector(7 downto 0) := (others => '0');
    signal w_reg      : signed(7 downto 0) := (others => '0');
    signal a_reg      : std_logic_vector(7 downto 0) := (others => '0');
    signal last_reg   : std_logic := '0';
    signal bit_idx    : unsigned(2 downto 0) := (others => '0');
    signal max_idx    : unsigned(2 downto 0) := (others => '0'); -- 1 (2b), 3 (4b), 7 (8b)
begin

    SD_AXIS_TREADY <= '1' when state = WAIT_FOR_VALUES else '0';
    MO_AXIS_TVALID <= '1' when state = SEND_RESULT else '0';
    MO_AXIS_TLAST  <= '1' when state = SEND_RESULT else '0';
    MO_AXIS_TDATA  <= std_logic_vector(acc);
    MO_AXIS_TID    <= tid_reg;

    process (ACLK) is
        variable mode_bits : std_logic_vector(1 downto 0);
        variable shifted_w : signed(31 downto 0);
    begin
        if rising_edge(ACLK) then
            if ARESETN = '0' then
                state    <= WAIT_FOR_VALUES;
                acc      <= (others => '0');
                tid_reg  <= (others => '0');
                w_reg    <= (others => '0');
                a_reg    <= (others => '0');
                last_reg <= '0';
                bit_idx  <= (others => '0');
                max_idx  <= (others => '0');
            else
                case state is
                    when WAIT_FOR_VALUES =>
                        if SD_AXIS_TVALID = '1' then
                            tid_reg  <= SD_AXIS_TID;
                            last_reg <= SD_AXIS_TLAST;

                            if SD_AXIS_TUSER = '1' then
                                -- Load signed 16-bit initial bias
                                acc <= resize(signed(SD_AXIS_TDATA(15 downto 0)), 32);
                                if SD_AXIS_TLAST = '1' then
                                    state <= SEND_RESULT;
                                end if;
                            else
                                mode_bits := SD_AXIS_TDATA(17 downto 16);
                                case mode_bits is
                                    when "00" => -- 2-bit signed
                                        w_reg   <= resize(signed(SD_AXIS_TDATA(9 downto 8)), 8);
                                        a_reg   <= "000000" & SD_AXIS_TDATA(1 downto 0);
                                        max_idx <= to_unsigned(1, 3);
                                    when "01" => -- 4-bit signed
                                        w_reg   <= resize(signed(SD_AXIS_TDATA(11 downto 8)), 8);
                                        a_reg   <= "0000" & SD_AXIS_TDATA(3 downto 0);
                                        max_idx <= to_unsigned(3, 3);
                                    when others => -- "10" = 8-bit signed
                                        w_reg   <= signed(SD_AXIS_TDATA(15 downto 8));
                                        a_reg   <= SD_AXIS_TDATA(7 downto 0);
                                        max_idx <= to_unsigned(7, 3);
                                end case;
                                bit_idx <= (others => '0');
                                state   <= COMPUTE;
                            end if;
                        end if;

                    when COMPUTE =>
                        -- Bit-serial two's complement MAC:
                        -- Add (w << bit_idx) for bits 0..max_idx-1, subtract for sign bit (max_idx)
                        shifted_w := shift_left(resize(w_reg, 32), to_integer(bit_idx));
                        if a_reg(to_integer(bit_idx)) = '1' then
                            if bit_idx = max_idx then
                                acc <= acc - shifted_w;
                            else
                                acc <= acc + shifted_w;
                            end if;
                        end if;

                        if bit_idx = max_idx then
                            if last_reg = '1' then
                                state <= SEND_RESULT;
                            else
                                state <= WAIT_FOR_VALUES;
                            end if;
                        else
                            bit_idx <= bit_idx + 1;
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
