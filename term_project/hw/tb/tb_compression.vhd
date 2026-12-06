----------------------------------------------------------------------------------
-- [Iter4 v3] Added: Self-Checking Testbench for RLC-4 vs. 1-bit Bitmask Codecs
--
-- Verifies 100% bit-exact lossless encode -> decode roundtrip on a 64-byte
-- sparse activation vector (zero_point = -128, ~75% sparsity including runs > 15
-- and fragmented zeros), and reports compressed byte sizes for both schemes.
----------------------------------------------------------------------------------

library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity tb_compression is
end tb_compression;

architecture Behavioral of tb_compression is
    constant CLK_PERIOD : time := 10 ns;
    constant N_ELEMS    : integer := 64;
    constant ZP_VAL     : std_logic_vector(7 downto 0) := std_logic_vector(to_signed(-128, 8));

    type byte_arr_t is array (0 to N_ELEMS-1) of std_logic_vector(7 downto 0);
    type sym_arr_t  is array (0 to N_ELEMS-1) of std_logic_vector(11 downto 0);
    type bit_arr_t  is array (0 to N_ELEMS-1) of std_logic;

    signal clk : std_logic := '0';
    signal rst : std_logic := '1';

    -- Shared encoder inputs
    signal enc_in_valid : std_logic := '0';
    signal enc_in_last  : std_logic := '0';
    signal enc_in_data  : std_logic_vector(7 downto 0) := (others => '0');

    -- RLC4 signals
    signal rlc_enc_valid : std_logic;
    signal rlc_enc_last  : std_logic;
    signal rlc_enc_sym   : std_logic_vector(11 downto 0);
    signal rlc_dec_valid : std_logic := '0';
    signal rlc_dec_ready : std_logic;
    signal rlc_dec_last  : std_logic := '0';
    signal rlc_dec_sym   : std_logic_vector(11 downto 0) := (others => '0');
    signal rlc_out_valid : std_logic;
    signal rlc_out_last  : std_logic;
    signal rlc_out_data  : std_logic_vector(7 downto 0);

    -- Bitmask signals
    signal bm_nz_valid   : std_logic;
    signal bm_nz_data    : std_logic_vector(7 downto 0);
    signal bm_msk_valid  : std_logic;
    signal bm_msk_last   : std_logic;
    signal bm_msk_byte   : std_logic_vector(7 downto 0);
    signal bm_dec_mvalid : std_logic := '0';
    signal bm_dec_mready : std_logic;
    signal bm_dec_mbyte  : std_logic_vector(7 downto 0) := (others => '0');
    signal bm_dec_nvalid : std_logic := '0';
    signal bm_dec_nready : std_logic;
    signal bm_dec_ndata  : std_logic_vector(7 downto 0) := (others => '0');
    signal bm_out_valid  : std_logic;
    signal bm_out_data   : std_logic_vector(7 downto 0);

begin

    clk <= not clk after CLK_PERIOD / 2;

    u_rlc: entity work.rlc4_codec_top
        port map(
            clk           => clk,
            rst           => rst,
            zero_point    => ZP_VAL,
            enc_in_valid  => enc_in_valid,
            enc_in_last   => enc_in_last,
            enc_in_data   => enc_in_data,
            enc_out_valid => rlc_enc_valid,
            enc_out_last  => rlc_enc_last,
            enc_out_sym   => rlc_enc_sym,
            dec_in_valid  => rlc_dec_valid,
            dec_in_ready  => rlc_dec_ready,
            dec_in_last   => rlc_dec_last,
            dec_in_sym    => rlc_dec_sym,
            dec_out_valid => rlc_out_valid,
            dec_out_last  => rlc_out_last,
            dec_out_data  => rlc_out_data
        );

    u_bm: entity work.bitmask_codec_top
        port map(
            clk            => clk,
            rst            => rst,
            zero_point     => ZP_VAL,
            enc_in_valid   => enc_in_valid,
            enc_in_last    => enc_in_last,
            enc_in_data    => enc_in_data,
            enc_nz_valid   => bm_nz_valid,
            enc_nz_data    => bm_nz_data,
            enc_mask_valid => bm_msk_valid,
            enc_mask_last  => bm_msk_last,
            enc_mask_byte  => bm_msk_byte,
            dec_mask_valid => bm_dec_mvalid,
            dec_mask_ready => bm_dec_mready,
            dec_mask_byte  => bm_dec_mbyte,
            dec_nz_valid   => bm_dec_nvalid,
            dec_nz_ready   => bm_dec_nready,
            dec_nz_data    => bm_dec_ndata,
            dec_out_valid  => bm_out_valid,
            dec_out_data   => bm_out_data
        );

    stim_proc: process
        variable orig_vec   : byte_arr_t := (others => ZP_VAL);
        variable rlc_syms   : sym_arr_t  := (others => (others => '0'));
        variable rlc_lasts  : bit_arr_t  := (others => '0');
        variable rlc_cnt    : integer := 0;

        variable bm_masks   : byte_arr_t := (others => (others => '0'));
        variable bm_nzs     : byte_arr_t := (others => (others => '0'));
        variable bm_mcnt    : integer := 0;
        variable bm_ncnt    : integer := 0;

        variable rlc_rec_idx : integer := 0;
        variable bm_rec_idx  : integer := 0;
        variable rlc_errs    : integer := 0;
        variable bm_errs     : integer := 0;
        variable m_ptr       : integer := 0;
        variable n_ptr       : integer := 0;
    begin
        -- Build 64-byte sparse test vector (~75% zeros, includes 18-zero run > 15 + fragmented zeros)
        orig_vec(0)  := std_logic_vector(to_signed(14, 8));
        orig_vec(3)  := std_logic_vector(to_signed(-127, 8));
        orig_vec(5)  := std_logic_vector(to_signed(0, 8));
        orig_vec(6)  := std_logic_vector(to_signed(127, 8));
        -- Indices 7..24 are 18 consecutive zeros (> 15 max run!)
        orig_vec(25) := std_logic_vector(to_signed(42, 8));
        orig_vec(26) := std_logic_vector(to_signed(-10, 8));
        orig_vec(31) := std_logic_vector(to_signed(99, 8));
        orig_vec(33) := std_logic_vector(to_signed(7, 8));
        orig_vec(40) := std_logic_vector(to_signed(-55, 8));
        orig_vec(45) := std_logic_vector(to_signed(12, 8));
        orig_vec(46) := std_logic_vector(to_signed(13, 8));
        orig_vec(50) := std_logic_vector(to_signed(-1, 8));
        orig_vec(55) := std_logic_vector(to_signed(88, 8));
        orig_vec(58) := std_logic_vector(to_signed(3, 8));
        orig_vec(60) := std_logic_vector(to_signed(64, 8));
        -- Indices 61..63 are trailing zeros

        rst <= '1';
        wait for 3 * CLK_PERIOD;
        wait until rising_edge(clk);
        rst <= '0';

        -- 1) Stream all 64 activations into both encoders simultaneously
        for i in 0 to N_ELEMS-1 loop
            enc_in_valid <= '1';
            enc_in_data  <= orig_vec(i);
            if i = N_ELEMS-1 then
                enc_in_last <= '1';
            else
                enc_in_last <= '0';
            end if;
            wait until rising_edge(clk);
            if rlc_enc_valid = '1' then
                rlc_syms(rlc_cnt)  := rlc_enc_sym;
                rlc_lasts(rlc_cnt) := rlc_enc_last;
                rlc_cnt := rlc_cnt + 1;
            end if;
            if bm_nz_valid = '1' then
                bm_nzs(bm_ncnt) := bm_nz_data;
                bm_ncnt := bm_ncnt + 1;
            end if;
            if bm_msk_valid = '1' then
                bm_masks(bm_mcnt) := bm_msk_byte;
                bm_mcnt := bm_mcnt + 1;
            end if;
        end loop;

        enc_in_valid <= '0';
        enc_in_last  <= '0';
        for w in 0 to 2 loop
            wait until rising_edge(clk);
            if rlc_enc_valid = '1' then
                rlc_syms(rlc_cnt)  := rlc_enc_sym;
                rlc_lasts(rlc_cnt) := rlc_enc_last;
                rlc_cnt := rlc_cnt + 1;
            end if;
            if bm_nz_valid = '1' then
                bm_nzs(bm_ncnt) := bm_nz_data;
                bm_ncnt := bm_ncnt + 1;
            end if;
            if bm_msk_valid = '1' then
                bm_masks(bm_mcnt) := bm_msk_byte;
                bm_mcnt := bm_mcnt + 1;
            end if;
        end loop;

        -- 2) Decode RLC-4 stream and verify 100% bit-exact match
        for s in 0 to rlc_cnt-1 loop
            while rlc_dec_ready = '0' loop
                wait until rising_edge(clk);
                if rlc_out_valid = '1' then
                    if rlc_out_data /= orig_vec(rlc_rec_idx) then
                        rlc_errs := rlc_errs + 1;
                    end if;
                    rlc_rec_idx := rlc_rec_idx + 1;
                end if;
            end loop;
            rlc_dec_valid <= '1';
            rlc_dec_sym   <= rlc_syms(s);
            rlc_dec_last  <= rlc_lasts(s);
            wait until rising_edge(clk);
            if rlc_out_valid = '1' then
                if rlc_out_data /= orig_vec(rlc_rec_idx) then
                    rlc_errs := rlc_errs + 1;
                end if;
                rlc_rec_idx := rlc_rec_idx + 1;
            end if;
            rlc_dec_valid <= '0';
        end loop;

        for w in 0 to 30 loop
            wait until rising_edge(clk);
            if rlc_out_valid = '1' then
                if rlc_out_data /= orig_vec(rlc_rec_idx) then
                    rlc_errs := rlc_errs + 1;
                end if;
                rlc_rec_idx := rlc_rec_idx + 1;
            end if;
        end loop;

        -- 3) Decode 1-bit Bitmask stream and verify 100% bit-exact match
        m_ptr := 0;
        n_ptr := 0;
        for cyc in 0 to 120 loop
            if m_ptr < bm_mcnt then
                bm_dec_mvalid <= '1';
                bm_dec_mbyte  <= bm_masks(m_ptr);
            else
                bm_dec_mvalid <= '0';
            end if;
            if n_ptr < bm_ncnt then
                bm_dec_nvalid <= '1';
                bm_dec_ndata  <= bm_nzs(n_ptr);
            else
                bm_dec_nvalid <= '0';
            end if;

            wait until rising_edge(clk);
            if bm_dec_mvalid = '1' and bm_dec_mready = '1' then
                m_ptr := m_ptr + 1;
            end if;
            if bm_dec_nvalid = '1' and bm_dec_nready = '1' then
                n_ptr := n_ptr + 1;
            end if;
            if bm_out_valid = '1' then
                if bm_out_data /= orig_vec(bm_rec_idx) then
                    bm_errs := bm_errs + 1;
                end if;
                bm_rec_idx := bm_rec_idx + 1;
            end if;
        end loop;

        report "=== ITER 4 (v3) COMPRESSION CODEC ROUNDTRIP SUMMARY ===";
        report "Raw Input Bytes : " & integer'image(N_ELEMS);
        report "RLC-4 Symbols   : " & integer'image(rlc_cnt) & " (" & integer'image((rlc_cnt*12 + 7)/8) & " bytes) | Decoded=" & integer'image(rlc_rec_idx) & " | Errors=" & integer'image(rlc_errs);
        report "Bitmask Bytes   : " & integer'image(bm_mcnt + bm_ncnt) & " (" & integer'image(bm_mcnt) & " mask + " & integer'image(bm_ncnt) & " nz) | Decoded=" & integer'image(bm_rec_idx) & " | Errors=" & integer'image(bm_errs);

        assert (rlc_rec_idx = N_ELEMS and rlc_errs = 0) report "RLC-4 DECODE MISMATCH!" severity failure;
        assert (bm_rec_idx = N_ELEMS and bm_errs = 0)   report "BITMASK DECODE MISMATCH!" severity failure;
        report "ALL COMPRESSION CODEC TESTS PASSED (100% LOSSLESS)!";
        assert false report "Simulation Complete!" severity failure;
    end process;

end Behavioral;
