----------------------------------------------------------------------
-- Author:      Ludvig Snihs
-- Date:
-- Description: Correlate the 5x5 window with the 8-direction Sobel kernels
--              (G0, G45, G90, G135 in scripts/model/sobel.py)
--
--              - 180-315 deg = same kernels negated
--              - each kernel is antisymmetric (X = center, . never used)
--
--              .   f-  .   b-  .      G90  = 4h + 2d + 2e - b + f
--              c-  d-  v-  e+  a+     G45  = 4h + 4v + 2d + a + b
--              .   h-  X   h+  .      G0   = 4v + 2d - 2e - a + c
--              a-  e-  v+  d+  c+     G135 = 4h - 4v + 2e + c - f
--              .   b+  .   f+  .
-- 
--              where: 
--              - the a-h differences was deduced from the kernels (in .py file)
--              - a = (a+) - (a-)
--
--              magnitude = max |Gd|, dir = winning kernel + its sign
----------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
-- 
use work.sobel_pkg.all;
-- 
entity sobel_8d is
    generic (
        G_INPUT_DATA_WIDTH  : natural := 8;
        G_OUTPUT_DATA_WIDTH : natural := 12
    );
    port (
        clk   : in std_logic;
        reset : in std_logic;
        -- Input
        i_matrix_5x5_data  : in t_array_of_array_of_slv(0 to 4)(0 to 4)(G_INPUT_DATA_WIDTH - 1 downto 0);
        i_matrix_5x5_valid : in std_logic;
        -- Output
        o_magnitude : out std_logic_vector(G_OUTPUT_DATA_WIDTH - 1 downto 0);
        o_dir       : out std_logic_vector(2 downto 0);
        o_valid     : out std_logic
    );
end entity sobel_8d;

architecture rtl of sobel_8d is
    ---------------
    -- Constants
    ---------------
    constant C_DIFF_WIDTH     : positive := G_INPUT_DATA_WIDTH + 1; -- +1 sign extension
    constant C_GRAD_WIDTH     : positive := C_DIFF_WIDTH + 4;       -- +4 growth
    constant C_ABS_GRAD_WIDTH : positive := C_GRAD_WIDTH - 1;       -- -1 sign extension

    ---------------
    -- Signals
    ---------------
    signal r_diff_a       : signed(C_DIFF_WIDTH - 1 downto 0)       := (others => '0');
    signal r_diff_b       : signed(C_DIFF_WIDTH - 1 downto 0)       := (others => '0');
    signal r_diff_c       : signed(C_DIFF_WIDTH - 1 downto 0)       := (others => '0');
    signal r_diff_d       : signed(C_DIFF_WIDTH - 1 downto 0)       := (others => '0');
    signal r_diff_e       : signed(C_DIFF_WIDTH - 1 downto 0)       := (others => '0');
    signal r_diff_f       : signed(C_DIFF_WIDTH - 1 downto 0)       := (others => '0');
    signal r_diff_h       : signed(C_DIFF_WIDTH - 1 downto 0)       := (others => '0');
    signal r_diff_v       : signed(C_DIFF_WIDTH - 1 downto 0)       := (others => '0');
    signal r_grad_0       : signed(C_GRAD_WIDTH - 1 downto 0)       := (others => '0');
    signal r_grad_45      : signed(C_GRAD_WIDTH - 1 downto 0)       := (others => '0');
    signal r_grad_90      : signed(C_GRAD_WIDTH - 1 downto 0)       := (others => '0');
    signal r_grad_135     : signed(C_GRAD_WIDTH - 1 downto 0)       := (others => '0');
    signal r_winner_a_mag : unsigned(C_ABS_GRAD_WIDTH - 1 downto 0) := (others => '0');
    signal r_winner_a_dir : std_logic_vector(2 downto 0)            := (others => '0');
    signal r_winner_b_mag : unsigned(C_ABS_GRAD_WIDTH - 1 downto 0) := (others => '0');
    signal r_winner_b_dir : std_logic_vector(2 downto 0)            := (others => '0');
    signal r_magnitude    : unsigned(C_ABS_GRAD_WIDTH - 1 downto 0) := (others => '0');
    signal r_dir          : std_logic_vector(2 downto 0)            := (others => '0');
    signal r_valid        : std_logic                               := '0';
    signal r_valid_d1     : std_logic                               := '0';
    signal r_valid_d2     : std_logic                               := '0';
    signal r_valid_d3     : std_logic                               := '0';

    ---------------
    -- Functions
    ---------------
    function f_diff (a, b : std_logic_vector) return signed is
        -- Calculate signed diff of two unsigned
        variable v_diff : signed(a'length downto 0); -- sign extended
    begin
        v_diff := (
            resize(signed('0' & a), v_diff'length) -
            resize(signed('0' & b), v_diff'length)
            );
        return v_diff;
    end function;
begin
    -- =============================================================================
    o_magnitude <= std_logic_vector(r_magnitude);
    o_dir       <= r_dir;
    o_valid     <= r_valid_d3;
    -- =============================================================================
    p_main : process (clk)
        variable v_g0_abs   : unsigned(C_ABS_GRAD_WIDTH - 1 downto 0);
        variable v_g45_abs  : unsigned(C_ABS_GRAD_WIDTH - 1 downto 0);
        variable v_g90_abs  : unsigned(C_ABS_GRAD_WIDTH - 1 downto 0);
        variable v_g135_abs : unsigned(C_ABS_GRAD_WIDTH - 1 downto 0);
    begin
        if rising_edge(clk) then
            --------------
            -- PIPE 0
            --------------
            -- calc 8 differences
            r_diff_a <= f_diff(
                a => i_matrix_5x5_data(1)(4),
                b => i_matrix_5x5_data(3)(0)
                );
            r_diff_b <= f_diff(
                a => i_matrix_5x5_data(4)(1),
                b => i_matrix_5x5_data(0)(3)
                );
            r_diff_c <= f_diff(
                a => i_matrix_5x5_data(3)(4),
                b => i_matrix_5x5_data(1)(0)
                );
            r_diff_d <= f_diff(
                a => i_matrix_5x5_data(3)(3),
                b => i_matrix_5x5_data(1)(1)
                );
            r_diff_e <= f_diff(
                a => i_matrix_5x5_data(1)(3),
                b => i_matrix_5x5_data(3)(1)
                );
            r_diff_f <= f_diff(
                a => i_matrix_5x5_data(4)(3),
                b => i_matrix_5x5_data(0)(1)
                );
            r_diff_h <= f_diff(
                a => i_matrix_5x5_data(2)(3),
                b => i_matrix_5x5_data(2)(1)
                );
            r_diff_v <= f_diff(
                a => i_matrix_5x5_data(3)(2),
                b => i_matrix_5x5_data(1)(2)
                );

            r_valid <= i_matrix_5x5_valid;

            --------------
            -- PIPE 1
            --------------
            -- calculate gradients

            -- G90  = 4h + 2d + 2e - b + f
            r_grad_90 <= (
                shift_left(resize(r_diff_h, C_GRAD_WIDTH), 2) +
                shift_left(resize(r_diff_d, C_GRAD_WIDTH), 1) +
                shift_left(resize(r_diff_e, C_GRAD_WIDTH), 1) -
                resize(r_diff_b, C_GRAD_WIDTH) +
                resize(r_diff_f, C_GRAD_WIDTH)
                );
            -- G45  = 4h + 4v + 2d + a + b
            r_grad_45 <= (
                shift_left(resize(r_diff_h, C_GRAD_WIDTH), 2) +
                shift_left(resize(r_diff_v, C_GRAD_WIDTH), 2) +
                shift_left(resize(r_diff_d, C_GRAD_WIDTH), 1) +
                resize(r_diff_a, C_GRAD_WIDTH) +
                resize(r_diff_b, C_GRAD_WIDTH)
                );
            -- G0   = 4v + 2d - 2e - a + c
            r_grad_0 <= (
                shift_left(resize(r_diff_v, C_GRAD_WIDTH), 2) +
                shift_left(resize(r_diff_d, C_GRAD_WIDTH), 1) -
                shift_left(resize(r_diff_e, C_GRAD_WIDTH), 1) -
                resize(r_diff_a, C_GRAD_WIDTH) +
                resize(r_diff_c, C_GRAD_WIDTH)
                );
            -- G135 = 4h - 4v + 2e + c - f
            r_grad_135 <= (
                shift_left(resize(r_diff_h, C_GRAD_WIDTH), 2) -
                shift_left(resize(r_diff_v, C_GRAD_WIDTH), 2) +
                shift_left(resize(r_diff_e, C_GRAD_WIDTH), 1) +
                resize(r_diff_c, C_GRAD_WIDTH) -
                resize(r_diff_f, C_GRAD_WIDTH)
                );

            r_valid_d1 <= r_valid;
            --------------
            -- PIPE 2
            --------------
            -- calc abs and find max
            v_g0_abs   := resize(unsigned(abs(r_grad_0)), C_ABS_GRAD_WIDTH);
            v_g45_abs  := resize(unsigned(abs(r_grad_45)), C_ABS_GRAD_WIDTH);
            v_g90_abs  := resize(unsigned(abs(r_grad_90)), C_ABS_GRAD_WIDTH);
            v_g135_abs := resize(unsigned(abs(r_grad_135)), C_ABS_GRAD_WIDTH);

            -- order: 90, G45, G0, G135 (according to scripts/model/sobel.py)
            -- branch a
            if (v_g90_abs >= v_g45_abs) then
                r_winner_a_mag <= v_g90_abs;
                r_winner_a_dir <= "000"; -- 0
                if (r_grad_90(r_grad_90'high) = '1') then
                    r_winner_a_dir <= "100"; -- 4
                end if;
            else
                r_winner_a_mag <= v_g45_abs;
                r_winner_a_dir <= "001"; -- 1
                if (r_grad_45(r_grad_45'high) = '1') then
                    r_winner_a_dir <= "101"; -- 5
                end if;
            end if;
            -- branch b
            if (v_g0_abs >= v_g135_abs) then
                r_winner_b_mag <= v_g0_abs;
                r_winner_b_dir <= "010"; -- 2
                if (r_grad_0(r_grad_0'high) = '1') then
                    r_winner_b_dir <= "110"; -- 6
                end if;
            else
                r_winner_b_mag <= v_g135_abs;
                r_winner_b_dir <= "111"; -- 7
                if (r_grad_135(r_grad_135'high) = '1') then
                    r_winner_b_dir <= "011"; -- 3
                end if;
            end if;

            r_valid_d2 <= r_valid_d1;

            --------------
            -- PIPE 3
            --------------
            -- choose dir and magnitude from comparisons
            if (r_winner_a_mag >= r_winner_b_mag) then
                r_magnitude <= r_winner_a_mag;
                r_dir       <= r_winner_a_dir;
            else
                r_magnitude <= r_winner_b_mag;
                r_dir       <= r_winner_b_dir;
            end if;

            r_valid_d3 <= r_valid_d2;

            --------------
            -- reset
            --------------
            if (reset = '1') then
                r_valid    <= '0';
                r_valid_d1 <= '0';
                r_valid_d2 <= '0';
                r_valid_d3 <= '0';
            end if;
        end if;
    end process;
    -- =============================================================================
end architecture;