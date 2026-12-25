----------------------------------------------------------------------
-- Author:      Ludvig Snihs
-- Date:
-- Description: Effectively correlate the input 5x5 over the center 3x3
--              pixels using the Sobel 2-dimension kernel.
----------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
-- 
use work.sobel_pkg.all;
-- 
entity sobel_2d is
    generic (
        G_INPUT_DATA_WIDTH  : natural := 8;
        G_OUTPUT_DATA_WIDTH : natural := 12 -- matches sobel_8d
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
end entity sobel_2d;

architecture rtl of sobel_2d is
    -----------------
    -- Constants
    -----------------
    constant C_SUM_WIDTH      : natural := G_INPUT_DATA_WIDTH + 2; -- 1-2-1 sum, max 4*255
    constant C_GRADIENT_WIDTH : natural := C_SUM_WIDTH + 1;        -- signed difference
    constant C_THR_WIDTH      : natural := C_SUM_WIDTH + 7;
    -----------------
    -- Signals
    -----------------
    signal r_left, r_right      : unsigned(C_SUM_WIDTH - 1 downto 0)         := (others => '0');
    signal r_upper, r_lower     : unsigned(C_SUM_WIDTH - 1 downto 0)         := (others => '0');
    signal r_gx, r_gy           : signed(C_GRADIENT_WIDTH - 1 downto 0)      := (others => '0');
    signal r_valid              : std_logic                                  := '0';
    signal r_valid_d1           : std_logic                                  := '0';
    signal r_valid_d2           : std_logic                                  := '0';
    signal r_valid_d3           : std_logic                                  := '0';
    signal r_horiz_thr_a        : unsigned(C_THR_WIDTH - 1 downto 0)         := (others => '0');
    signal r_vert_thr_a         : unsigned(C_THR_WIDTH - 1 downto 0)         := (others => '0');
    signal r_gx_abs, r_gy_abs   : unsigned(G_OUTPUT_DATA_WIDTH - 1 downto 0) := (others => '0');
    signal r_magnitude          : unsigned(G_OUTPUT_DATA_WIDTH - 1 downto 0) := (others => '0');
    signal r_magnitude_d1       : unsigned(G_OUTPUT_DATA_WIDTH - 1 downto 0) := (others => '0');
    signal r_gx_sign, r_gy_sign : std_logic                                  := '0';
    signal r_dir                : std_logic_vector(2 downto 0)               := (others => '0');
    -----------------
    -- Functions
    -----------------
    function f_add (a, b, c : in std_logic_vector) return unsigned is
        variable v_res          : unsigned(C_SUM_WIDTH - 1 downto 0);
    begin
        v_res := resize(unsigned(a), C_SUM_WIDTH) +
            shift_left(resize(unsigned(b), C_SUM_WIDTH), 1) +
            resize(unsigned(c), C_SUM_WIDTH);
        return v_res;
    end function;

    function f_calc_53 (
        sig : in unsigned
    ) return unsigned is
        variable v_res : unsigned(C_THR_WIDTH - 1 downto 0);
    begin
        v_res := SHIFT_LEFT(resize(sig, C_THR_WIDTH), 5) + SHIFT_LEFT(resize(sig, C_THR_WIDTH), 4) + SHIFT_LEFT(resize(sig, C_THR_WIDTH), 2) + resize(sig, C_THR_WIDTH);
        return v_res;
    end function;
begin
    -- =============================================================================
    o_magnitude <= std_logic_vector(r_magnitude_d1);
    o_dir       <= r_dir;
    o_valid     <= r_valid_d3;
    -- =============================================================================
    p_main : process (clk)
        variable v_gx_abs      : unsigned(G_OUTPUT_DATA_WIDTH - 1 downto 0);
        variable v_gy_abs      : unsigned(G_OUTPUT_DATA_WIDTH - 1 downto 0);
        variable v_horiz_thr_b : unsigned(C_THR_WIDTH - 1 downto 0);
        variable v_vert_thr_b  : unsigned(C_THR_WIDTH - 1 downto 0);
        variable v_signs       : std_logic_vector(1 downto 0);
    begin
        if rising_edge(clk) then
            -----------
            -- PIPE 0
            -----------
            -- Gx
            r_left  <= f_add(i_matrix_5x5_data(1)(1), i_matrix_5x5_data(2)(1), i_matrix_5x5_data(3)(1));
            r_right <= f_add(i_matrix_5x5_data(1)(3), i_matrix_5x5_data(2)(3), i_matrix_5x5_data(3)(3));
            -- Gy
            r_upper <= f_add(i_matrix_5x5_data(1)(1), i_matrix_5x5_data(1)(2), i_matrix_5x5_data(1)(3));
            r_lower <= f_add(i_matrix_5x5_data(3)(1), i_matrix_5x5_data(3)(2), i_matrix_5x5_data(3)(3));
            -- valid
            r_valid <= i_matrix_5x5_valid;

            -----------
            -- PIPE 1
            -----------
            r_gx       <= signed(resize(r_right, C_GRADIENT_WIDTH)) - signed(resize(r_left, C_GRADIENT_WIDTH));
            r_gy       <= signed(resize(r_lower, C_GRADIENT_WIDTH)) - signed(resize(r_upper, C_GRADIENT_WIDTH));
            r_valid_d1 <= r_valid;

            -----------
            -- PIPE 2
            -----------
            -- Magnitude
            v_gx_abs := unsigned(abs(resize(r_gx, G_OUTPUT_DATA_WIDTH)));
            v_gy_abs := unsigned(abs(resize(r_gy, G_OUTPUT_DATA_WIDTH)));
            r_gx_abs    <= v_gx_abs;
            r_gy_abs    <= v_gy_abs;
            r_magnitude <= v_gx_abs + v_gy_abs;

            -- Calc (53 * ax) and (53 * ay)
            r_horiz_thr_a <= f_calc_53(v_gx_abs);
            r_vert_thr_a  <= f_calc_53(v_gy_abs);

            -- fetch sign
            r_gx_sign <= r_gx(r_gx'high);
            r_gy_sign <= r_gy(r_gy'high);

            r_valid_d2 <= r_valid_d1;

            -----------
            -- PIPE 3
            -----------
            r_magnitude_d1 <= r_magnitude;
            -- Calc (128 * ax) and (128 * ay)
            -- note the flip in x & y
            v_horiz_thr_b := shift_left(resize(r_gy_abs, C_THR_WIDTH), 7);
            v_vert_thr_b  := shift_left(resize(r_gx_abs, C_THR_WIDTH), 7);
            v_signs       := r_gx_sign & r_gy_sign;

            -- find direction
            if (v_horiz_thr_b < r_horiz_thr_a) then       -- horizontal
                r_dir <= std_logic_vector(to_unsigned(0, 3)); -- +x
                if (r_gx_sign = '1') then
                    r_dir <= std_logic_vector(to_unsigned(4, 3)); -- -x
                end if;
            elsif (v_vert_thr_b < r_vert_thr_a) then      -- vertical
                r_dir <= std_logic_vector(to_unsigned(2, 3)); -- +y
                if (r_gy_sign = '1') then
                    r_dir <= std_logic_vector(to_unsigned(6, 3)); -- -y
                end if;
            else -- diagonal
                case v_signs is
                    when "00"   => r_dir   <= std_logic_vector(to_unsigned(1, 3)); -- +x+y
                    when "01"   => r_dir   <= std_logic_vector(to_unsigned(7, 3)); -- +x-y
                    when "10"   => r_dir   <= std_logic_vector(to_unsigned(3, 3)); -- -x+y
                    when others => r_dir <= std_logic_vector(to_unsigned(5, 3));   -- -x-y
                end case;
            end if;

            r_valid_d3 <= r_valid_d2;
            --------------
            -- Reset
            --------------
            if (reset = '1') then
                r_valid    <= '0';
                r_valid_d1 <= '0';
                r_valid_d2 <= '0';
                r_valid_d3 <= '0';
                r_left     <= (others => '0');
                r_right    <= (others => '0');
                r_upper    <= (others => '0');
                r_lower    <= (others => '0');
            end if;
        end if;
    end process p_main;
    -- =============================================================================
end architecture;