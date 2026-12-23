----------------------------------------------------------------------
-- Author:      Ludvig Snihs
-- Date:
-- Description: Create a 5x5 window from streamed columns. 
----------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
-- 
use work.sobel_pkg.all;
-- 

entity window_5x5 is
    generic (
        G_DATA_WIDTH : natural := 8
    );
    port (
        clk   : in std_logic;
        reset : in std_logic;
        -- Input
        i_column_data  : in t_array_of_slv(0 to 4)(G_DATA_WIDTH - 1 downto 0);
        i_column_valid : in std_logic;
        -- Output
        o_window_5x5_data  : out t_array_of_array_of_slv(0 to 4)(0 to 4)(G_DATA_WIDTH - 1 downto 0);
        o_window_5x5_valid : out std_logic
    );
end entity window_5x5;

architecture rtl of window_5x5 is
    signal r_window_5x5   : t_array_of_array_of_slv(0 to 4)(0 to 4)(G_DATA_WIDTH - 1 downto 0) := (others => (others => (others => '0')));
    signal r_window_valid : std_logic                                                          := '0';
begin
    -- =============================================================================
    o_window_5x5_data  <= r_window_5x5;
    o_window_5x5_valid <= r_window_valid;
    -- =============================================================================
    -- Note that some re-ordering of indexes is done to match model
    --  model                     vs        not re-ordered 
    --          x-2  x-1   x                  (0)  (1)  (2)                
    --  y-2      10   20   30             (0)  90   60   30                
    --  y-1      40   50   60             (1)  80   50   20                
    --  y        70   80   90             (2)  70   40   10
    p_input_shift : process (clk)
    begin
        if rising_edge(clk) then
            r_window_valid <= i_column_valid;
            if (i_column_valid = '1') then
                for row in 0 to 4 loop
                    r_window_5x5(row) <= r_window_5x5(row)(1 to 4) & i_column_data(4 - row);
                end loop;
            end if;

            if (reset = '1') then
                r_window_valid <= '0';
            end if;
        end if;
    end process p_input_shift;
    -- =============================================================================
end architecture;