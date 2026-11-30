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

    function pack_8bit(w, a : integer) return std_logic_vector is
        variable res : std_logic_vector(31 downto 0) := (others => '0');
    begin
        res(17 downto 16) := "10";
        res(15 downto 8)  := std_logic_vector(to_signed(w, 8));
        res(7 downto 0)   := std_logic_vector(to_signed(a, 8));
        return res;
    end function;

    function pack_4bit(w1, a1, w0, a0 : integer) return std_logic_vector is
        variable res : std_logic_vector(31 downto 0) := (others => '0');
    begin
        res(17 downto 16) := "01";
        res(15 downto 12) := std_logic_vector(to_signed(w1, 4));
        res(11 downto 8)  := std_logic_vector(to_signed(a1, 4));
        res(7 downto 4)   := std_logic_vector(to_signed(w0, 4));
        res(3 downto 0)   := std_logic_vector(to_signed(a0, 4));
        return res;
    end function;

    function pack_2bit(w3, a3, w2, a2, w1, a1, w0, a0 : integer) return std_logic_vector is
        variable res : std_logic_vector(31 downto 0) := (others => '0');
    begin
        res(17 downto 16) := "00";
        res(15 downto 14) := std_logic_vector(to_signed(w3, 2));
        res(13 downto 12) := std_logic_vector(to_signed(a3, 2));
        res(11 downto 10) := std_logic_vector(to_signed(w2, 2));
        res(9 downto 8)   := std_logic_vector(to_signed(a2, 2));
        res(7 downto 6)   := std_logic_vector(to_signed(w1, 2));
        res(5 downto 4)   := std_logic_vector(to_signed(a1, 2));
        res(3 downto 2)   := std_logic_vector(to_signed(w0, 2));
        res(1 downto 0)   := std_logic_vector(to_signed(a0, 2));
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

        -- T1: 8-bit (-128)*(-128) = 16384
        send_beat(pack_8bit(-128, -128), '1');
        expect_out(16384, "8-bit min*min");

        -- T2: 8-bit multi-beat: (-2)*3 + 127*127 = 16123
        send_beat(pack_8bit(-2, 3), '0');
        send_beat(pack_8bit(127, 127), '1');
        expect_out(16123, "8-bit accumulate");

        -- T3: Runtime switch to 4-bit (2 parallel MACs in 1 beat): (-8)*(-8) + 7*(-3) = 43
        send_beat(pack_4bit(7, -3, -8, -8), '1');
        expect_out(43, "4-bit 2x parallel");

        -- T4: Runtime switch to 2-bit (4 parallel MACs in 1 beat): (-2)*(-2) + (-2)*1 + 1*1 + (-1)*(-2) = 5
        send_beat(pack_2bit(-1, -2, 1, 1, -2, 1, -2, -2), '1');
        expect_out(5, "2-bit 4x parallel");

        -- T5: Runtime switch back to 8-bit: 2 * 3 = 6 (Team 06)
        send_beat(pack_8bit(2, 3), '1');
        expect_out(6, "8-bit team06");

        report "ALL SPATIAL VARIABLE_MAC TESTS PASSED!";
        wait;
    end process;
end architecture behavior;
