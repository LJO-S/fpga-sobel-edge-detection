----------------------------------------------------------------------
-- Author:      Ludvig Snihs
-- Date:
-- Description: Line buffer from AXI-Stream image.
----------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;

entity line_buffer is
    generic (
        G_DATA_DEPTH : natural := 2048
    );
    port (
        clk   : in std_logic;
        reset : in std_logic;
        -- 

    );
end entity line_buffer;

architecture rtl of line_buffer is

begin

end architecture;