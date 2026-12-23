library ieee;
use ieee.std_logic_1164.all;

package sobel_pkg is
    -- Types
    type t_array_of_slv is array (natural range <>) of std_logic_vector;
    type t_array_of_array_of_slv is array (natural range <>) of t_array_of_slv;

end package;