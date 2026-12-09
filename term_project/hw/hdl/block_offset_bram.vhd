----------------------------------------------------------------------------------
-- [Iter5 v4] Block-Offset BRAM for Compressed 64 KB Activation Storage
-- Stores the 16-bit packed byte base address for each 32-pixel mask block.
-- Size: 4,096 x 16-bit = 8 KB (2 BRAM36 tiles on Zynq-7020).
-- Enables O(1) 2D random access into compressed 64 KB activation BRAM via:
--   packed_addr = block_offset[dense_addr >> 5] + popcount(mask & lower_bits)
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity block_offset_bram is
    generic(
        WORD_ADDR_WIDTH : integer := 12; -- 2^12 = 4,096 blocks (covers 131,072 pixels)
        OFFSET_WIDTH    : integer := 16  -- 16-bit byte address inside 64 KB packed BRAM
    );
    port(
        clk     : in  std_logic;
        rst     : in  std_logic;

        -- Read port (prefetched in parallel with bitmask_bram by index_gen)
        rd_en   : in  std_logic;
        rd_addr : in  std_logic_vector(WORD_ADDR_WIDTH-1 downto 0);
        rd_dout : out std_logic_vector(OFFSET_WIDTH-1 downto 0);

        -- Write port (driven by output_storage when flushing a compressed 32-pixel block)
        wr_en   : in  std_logic;
        wr_addr : in  std_logic_vector(WORD_ADDR_WIDTH-1 downto 0);
        wr_din  : in  std_logic_vector(OFFSET_WIDTH-1 downto 0)
    );
end block_offset_bram;

architecture Behavioral of block_offset_bram is
    constant NUM_BLOCKS : integer := 2 ** WORD_ADDR_WIDTH;
    type offset_ram_t is array (0 to NUM_BLOCKS - 1) of std_logic_vector(OFFSET_WIDTH-1 downto 0);

    signal r_ram  : offset_ram_t := (others => (others => '0'));
    signal r_dout : std_logic_vector(OFFSET_WIDTH-1 downto 0) := (others => '0');

    attribute ram_style : string;
    attribute ram_style of r_ram : signal is "block";
begin

    rd_dout <= r_dout;

    process(clk)
    begin
        if rising_edge(clk) then
            if (wr_en = '1') then
                r_ram(to_integer(unsigned(wr_addr))) <= wr_din;
            end if;
            if (rd_en = '1') then
                r_dout <= r_ram(to_integer(unsigned(rd_addr)));
            end if;
        end if;
    end process;

end Behavioral;
