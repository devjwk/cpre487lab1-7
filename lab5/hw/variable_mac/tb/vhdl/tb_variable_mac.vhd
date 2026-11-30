library IEEE;
use IEEE.std_logic_1164.all;
use IEEE.numeric_std.all;

entity tb_variable_mac is
end tb_variable_mac;

architecture behavior of tb_variable_mac is
    signal ACLK           : std_logic := '0';
    signal ARESETN        : std_logic := '0';
    signal SD_AXIS_TREADY : std_logic;
    signal SD_AXIS_TDATA  : std_logic_vector(31 downto 0) := (others => '0');
    signal SD_AXIS_TLAST  : std_logic := '0';
    signal SD_AXIS_TUSER  : std_logic := '0';
    signal SD_AXIS_TVALID : std_logic := '0';
    signal SD_AXIS_TID    : std_logic_vector(7 downto 0) := (others => '0');

    signal MO_AXIS_TVALID : std_logic;
    signal MO_AXIS_TDATA  : std_logic_vector(31 downto 0);
    signal MO_AXIS_TLAST  : std_logic;
    signal MO_AXIS_TREADY : std_logic := '1';
    signal MO_AXIS_TID    : std_logic_vector(7 downto 0);

    constant CLK_PERIOD : time := 10 ns;

    function pack_word(mode : std_logic_vector(1 downto 0); w : integer; a : integer) return std_logic_vector is
        variable res : std_logic_vector(31 downto 0) := (others => '0');
    begin
        res(17 downto 16) := mode;
        res(15 downto 8)  := std_logic_vector(to_signed(w, 8));
        res(7 downto 0)   := std_logic_vector(to_signed(a, 8));
        return res;
    end function;
begin
    uut: entity work.variable_mac
        port map (
            ACLK           => ACLK,
            ARESETN        => ARESETN,
            SD_AXIS_TREADY => SD_AXIS_TREADY,
            SD_AXIS_TDATA  => SD_AXIS_TDATA,
            SD_AXIS_TLAST  => SD_AXIS_TLAST,
            SD_AXIS_TUSER  => SD_AXIS_TUSER,
            SD_AXIS_TVALID => SD_AXIS_TVALID,
            SD_AXIS_TID    => SD_AXIS_TID,
            MO_AXIS_TVALID => MO_AXIS_TVALID,
            MO_AXIS_TDATA  => MO_AXIS_TDATA,
            MO_AXIS_TLAST  => MO_AXIS_TLAST,
            MO_AXIS_TREADY => MO_AXIS_TREADY,
            MO_AXIS_TID    => MO_AXIS_TID
        );

    clk_proc : process
    begin
        ACLK <= '0'; wait for CLK_PERIOD / 2;
        ACLK <= '1'; wait for CLK_PERIOD / 2;
    end process;

    stim_proc : process
        procedure send_beat(word : std_logic_vector(31 downto 0); last_bit : std_logic) is
        begin
            SD_AXIS_TDATA  <= word;
            SD_AXIS_TLAST  <= last_bit;
            SD_AXIS_TUSER  <= '0';
            SD_AXIS_TVALID <= '1';
            wait until rising_edge(ACLK) and SD_AXIS_TREADY = '1';
            SD_AXIS_TVALID <= '0';
            SD_AXIS_TLAST  <= '0';
        end procedure;

        procedure expect_out(expected : integer; name : string) is
            variable got : integer;
        begin
            wait until rising_edge(ACLK) and MO_AXIS_TVALID = '1' and MO_AXIS_TREADY = '1';
            got := to_integer(signed(MO_AXIS_TDATA));
            assert got = expected
                report "FAIL " & name & ": expected=" & integer'image(expected) & " got=" & integer'image(got)
                severity failure;
            report "PASS " & name & ": got=" & integer'image(got);
        end procedure;
    begin
        ARESETN <= '0';
        wait for 30 ns;
        ARESETN <= '1';
        wait until rising_edge(ACLK);

        -- T1: 8-bit (-128) * (-128) = 16384
        send_beat(pack_word("10", -128, -128), '1');
        expect_out(16384, "8-bit min*min");

        -- T2: 8-bit multi-beat: (-2)*3 + 127*127 = 16123
        send_beat(pack_word("10", -2, 3), '0');
        send_beat(pack_word("10", 127, 127), '1');
        expect_out(16123, "8-bit accumulate");

        -- T3: Runtime switch to 4-bit: (-8)*(-8) + 7*(-3) = 64 - 21 = 43
        send_beat(pack_word("01", -8, -8), '0');
        send_beat(pack_word("01", 7, -3), '1');
        expect_out(43, "4-bit accumulate");

        -- T4: Runtime switch to 2-bit: (-2)*(-2) + (-2)*(1) + (1)*(1) = 4 - 2 + 1 = 3
        send_beat(pack_word("00", -2, -2), '0');
        send_beat(pack_word("00", -2, 1), '0');
        send_beat(pack_word("00", 1, 1), '1');
        expect_out(3, "2-bit accumulate");

        -- T5: Runtime switch back to 8-bit: 2 * 3 = 6 (Team 06)
        send_beat(pack_word("10", 2, 3), '1');
        expect_out(6, "8-bit team06");

        report "ALL VARIABLE_MAC TESTS PASSED!";
        wait;
    end process;
end architecture behavior;
