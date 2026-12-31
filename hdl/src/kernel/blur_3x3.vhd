----------------------------------------------------------------------
-- Author:      Ludvig Snihs
-- Date:
-- Description: Blur the image using a "Gaussian" 3x3 kernel:
--                  | 1 2 1 | 
--              K = | 2 4 2 | / 16
--                  | 1 2 1 |
-- 
----------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
-- 
use work.sobel_pkg.all;
-- 
entity blur_3x3 is
    port (
        clk   : in std_logic;
        reset : in std_logic;
        -- cfg
        i_enable : in std_logic;
        -- Input
        i_column_data  : in t_array_of_slv(0 to 2)(7 downto 0);
        i_column_valid : in std_logic;
        -- Output
        o_pixel : out std_logic_vector(7 downto 0);
        o_valid : out std_logic
    );
end entity blur_3x3;

architecture rtl of blur_3x3 is
    -----------------
    -- Constants
    -----------------
    -----------------
    -- Signals
    -----------------
    signal r_valid           : std_logic                          := '0';
    signal r_valid_d1        : std_logic                          := '0';
    signal r_sum_shreg       : t_array_of_slv(0 to 2)(9 downto 0) := (others => (others => '0'));
    signal r_final_sum       : unsigned(7 downto 0)               := (others => '0');
    signal r_right_pixel     : std_logic_vector(7 downto 0)       := (others => '0');
    signal r_middle_pixel    : std_logic_vector(7 downto 0)       := (others => '0');
    signal r_middle_pixel_d1 : std_logic_vector(7 downto 0)       := (others => '0');
begin
    -- =============================================================================
    -- Combinatorial
    o_pixel <= std_logic_vector(r_final_sum) when (i_enable = '1') else r_middle_pixel_d1;
    o_valid <= r_valid_d1;
    -- =============================================================================
    -- The following process splits the kernel operation into two:
    --
    --                   |x1 x2 x3|
    -- PIPE 0: |1 2 1| * |x4 x5 x6| = |A B C|  (column sums)
    --                   |x7 x8 x9|
    --
    --                   |1|
    -- PIPE 1: |A B C| * |2| = A + 2B + C      (then / 16)
    --                   |1|
    --
    --         = (x1 + 2*x4 + x7) + 2*(x2 + 2*x5 + x8) + (x3 + 2*x6 + x9)
    --         = {what you'd get from the original 3x3}
    p_main : process (clk)
        variable v_sum       : unsigned(9 downto 0);
        variable v_final_sum : unsigned(11 downto 0);
    begin
        if rising_edge(clk) then
            -----------
            -- PIPE 0
            -----------
            -- first pass
            v_sum := resize(unsigned(i_column_data(0)), 10) +
                shift_left(resize(unsigned(i_column_data(1)), 10), 1) +
                resize(unsigned(i_column_data(2)), 10);
            if (i_column_valid = '1') then
                r_sum_shreg    <= std_logic_vector(v_sum) & r_sum_shreg(r_sum_shreg'low to r_sum_shreg'high - 1);
                r_right_pixel  <= i_column_data(1);
                r_middle_pixel <= r_right_pixel;
            end if;
            r_valid <= i_column_valid;
            -----------
            -- PIPE 1
            -----------
            r_valid_d1 <= r_valid;
            v_final_sum := resize(unsigned(r_sum_shreg(0)), 12) +
                shift_left(resize(unsigned(r_sum_shreg(1)), 12), 1) +
                resize(unsigned(r_sum_shreg(2)), 12);
            r_final_sum       <= v_final_sum(v_final_sum'high downto 4); -- div-by-16
            r_middle_pixel_d1 <= r_middle_pixel;

            -----------
            -- reset
            -----------
            if (reset = '1') then
                r_valid     <= '0';
                r_valid_d1  <= '0';
                r_sum_shreg <= (others => (others => '0'));
            end if;
        end if;
    end process p_main;
    -- =============================================================================
end architecture;