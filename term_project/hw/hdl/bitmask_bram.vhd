----------------------------------------------------------------------------------
-- [Iter2 v1] Added: Dual-Bank 1-bit Activation Bitmask BRAM
--
-- Stores 1 non-zero bit per quantized activation (1 = non-zero, 0 = equals zp).
-- Two 16 KB banks (4,096 x 32-bit words each, 8 BRAM36 tiles total) ping-pong
-- automatically with swap_activations:
--   swap_activations = '0' -> Bank 0 is read (input), Bank 1 is written (output)
--   swap_activations = '1' -> Bank 1 is read (input), Bank 0 is written (output)
--
-- CPRE 4870 Term Project (Jongwoo Kim, Team 06)
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity bitmask_bram is
    generic(
        WORD_ADDR_WIDTH : integer := 12; -- 4,096 words x 32 bits = 131,072 bits (128 KB activations)
        WORD_DATA_WIDTH : integer := 32
    );
    port(
        clk              : in  std_logic;
        rst              : in  std_logic;
        swap_activations : in  std_logic;

        -- Input-side read port (used by index_gen for zero-skipping lookahead)
        rd_en            : in  std_logic;
        rd_word_addr     : in  std_logic_vector(WORD_ADDR_WIDTH-1 downto 0);
        rd_word_dout     : out std_logic_vector(WORD_DATA_WIDTH-1 downto 0);

        -- Output-side read-modify-write port (used by output_storage)
        wr_en            : in  std_logic;
        wr_we            : in  std_logic;
        wr_word_addr     : in  std_logic_vector(WORD_ADDR_WIDTH-1 downto 0);
        wr_word_din      : in  std_logic_vector(WORD_DATA_WIDTH-1 downto 0);
        wr_word_dout     : out std_logic_vector(WORD_DATA_WIDTH-1 downto 0)
    );
end bitmask_bram;

architecture Behavioral of bitmask_bram is

    type ram_type is array (0 to (2**WORD_ADDR_WIDTH)-1) of std_logic_vector(WORD_DATA_WIDTH-1 downto 0);

    -- Infer Xilinx Block RAM for both ping-pong banks
    signal ram_bank0 : ram_type := (others => (others => '0'));
    signal ram_bank1 : ram_type := (others => (others => '0'));
    attribute ram_style : string;
    attribute ram_style of ram_bank0 : signal is "block";
    attribute ram_style of ram_bank1 : signal is "block";

    signal bank0_addr : std_logic_vector(WORD_ADDR_WIDTH-1 downto 0);
    signal bank0_en   : std_logic;
    signal bank0_we   : std_logic;
    signal bank0_dout : std_logic_vector(WORD_DATA_WIDTH-1 downto 0);

    signal bank1_addr : std_logic_vector(WORD_ADDR_WIDTH-1 downto 0);
    signal bank1_en   : std_logic;
    signal bank1_we   : std_logic;
    signal bank1_dout : std_logic_vector(WORD_DATA_WIDTH-1 downto 0);

    -- Registered swap select aligned with 1-cycle synchronous BRAM read latency
    signal r_swap_d1  : std_logic := '0';

begin

    -- Route read/write ports to Bank 0 and Bank 1 based on swap_activations
    bank0_addr <= rd_word_addr when swap_activations = '0' else wr_word_addr;
    bank0_en   <= rd_en        when swap_activations = '0' else wr_en;
    bank0_we   <= '0'          when swap_activations = '0' else wr_we;

    bank1_addr <= wr_word_addr when swap_activations = '0' else rd_word_addr;
    bank1_en   <= wr_en        when swap_activations = '0' else rd_en;
    bank1_we   <= wr_we        when swap_activations = '0' else '0';

    process(clk)
    begin
        if rising_edge(clk) then
            r_swap_d1 <= swap_activations;

            if (bank0_en = '1') then
                if (bank0_we = '1') then
                    ram_bank0(to_integer(unsigned(bank0_addr))) <= wr_word_din;
                end if;
                bank0_dout <= ram_bank0(to_integer(unsigned(bank0_addr)));
            end if;

            if (bank1_en = '1') then
                if (bank1_we = '1') then
                    ram_bank1(to_integer(unsigned(bank1_addr))) <= wr_word_din;
                end if;
                bank1_dout <= ram_bank1(to_integer(unsigned(bank1_addr)));
            end if;
        end if;
    end process;

    rd_word_dout <= bank0_dout when r_swap_d1 = '0' else bank1_dout;
    wr_word_dout <= bank1_dout when r_swap_d1 = '0' else bank0_dout;

end Behavioral;
