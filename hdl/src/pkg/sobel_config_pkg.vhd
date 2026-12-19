-- Generated from scripts/model/gen_pkgs.py (Config). Do not edit.
library ieee;
use ieee.std_logic_1164.all;

package sobel_config_pkg is
    type t_sobel_config is record
        blur       : std_logic;
        kernel     : std_logic;
        threshold  : std_logic_vector(15 downto 0); -- unsigned 0..65535
        gain_shift : std_logic_vector(3 downto 0);  -- unsigned 0..15
        out_fmt    : std_logic;
        img_height : std_logic_vector(11 downto 0); -- unsigned 0..4095
        img_width  : std_logic_vector(11 downto 0); -- unsigned 0..4095
    end record t_sobel_config;

    constant C_EMPTY_SOBEL_CONFIG : t_sobel_config := (
    blur    => '0',
    kernel  => '0',
    threshold => (others => '0'),
    gain_shift => (others => '0'),
    out_fmt => '0',
    img_height => (others => '0'),
    img_width => (others => '0')
    );

    constant C_DEFAULT_SOBEL_CONFIG : t_sobel_config := (
    blur       => '0',
    kernel     => '0',
    threshold  => "0000000001000000",
    gain_shift => "0100",
    out_fmt    => '0',
    img_height => "000000000000",
    img_width  => "000000000000"
    );
end package sobel_config_pkg;
