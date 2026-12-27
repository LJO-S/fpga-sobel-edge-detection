----------------------------------------------------------------------
-- Author:      Ludvig Snihs
-- Date:
-- Description: Does the threshold, gain shifting and output formatting.
----------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity post_processing is
    port (
        clk   : in std_logic;
        reset : in std_logic;
        -- Configuration
        i_threshold  : in std_logic_vector(15 downto 0);
        i_gain_shift : in std_logic_vector(3 downto 0);
        i_out_fmt    : in std_logic;
        -- Input
        i_magnitude : in std_logic_vector(11 downto 0);
        i_dir       : in std_logic_vector(2 downto 0);
        i_valid     : in std_logic;
        -- Output
        o_pixel : out std_logic_vector(7 downto 0);
        o_valid : out std_logic
    );
end entity post_processing;

architecture rtl of post_processing is
    -------------------
    -- Signals
    -------------------
    signal r_magnitude_postproc : unsigned(i_magnitude'range)   := (others => '0');
    signal r_dir                : std_logic_vector(i_dir'range) := (others => '0');
    signal r_valid, r_valid_d1  : std_logic                     := '0';
    signal r_output             : std_logic_vector(7 downto 0);
begin
    -- =============================================================================
    -- Combinatorial
    o_pixel <= r_output;
    o_valid <= r_valid_d1;
    -- =============================================================================
    p_main : process (clk)
    begin
        if rising_edge(clk) then
            ------------
            -- PIPE 0
            ------------
            -- Threshold and shift
            if (unsigned(i_magnitude) < unsigned(i_threshold)) then
                r_magnitude_postproc <= (others => '0');
            else
                r_magnitude_postproc <= shift_right(
                    unsigned(i_magnitude),
                    to_integer(unsigned(i_gain_shift))
                    );
            end if;
            r_valid <= i_valid;
            r_dir   <= i_dir;
            ------------
            -- PIPE 1
            ------------
            if (i_out_fmt = '1') then
                r_output <= std_logic_vector(
                    resize(minimum(r_magnitude_postproc, to_unsigned(255, 8)), 8)
                    );
            else
                if (r_magnitude_postproc = 0) then
                    r_output <= (others => '0');
                else
                    r_output <= std_logic_vector(
                        resize(minimum(r_magnitude_postproc, to_unsigned(31, 5)), 5)
                        ) & r_dir;
                end if;
            end if;
            r_valid_d1 <= r_valid;
            ------------
            -- reset
            ------------
            if (reset = '1') then
                r_valid    <= '0';
                r_valid_d1 <= '0';
            end if;
        end if;
    end process p_main;
    -- =============================================================================
end architecture;