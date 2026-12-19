-- Generated from scripts/model/config.py RegMap. Do not edit.
library ieee;
use ieee.std_logic_1164.all;

package sobel_regs_pkg is
  constant C_VER_NO_VALUE : std_logic_vector(31 downto 0) := x"00000001";
  constant C_REG_VER_NO : std_logic_vector(31 downto 0) := x"00000000";
  constant C_REG_BLUR : std_logic_vector(31 downto 0) := x"00000004";
  constant C_REG_KERNEL : std_logic_vector(31 downto 0) := x"00000008";
  constant C_REG_THRESHOLD : std_logic_vector(31 downto 0) := x"0000000C";
  constant C_REG_GAIN_SHIFT : std_logic_vector(31 downto 0) := x"00000010";
  constant C_REG_OUT_FMT : std_logic_vector(31 downto 0) := x"00000014";
  constant C_REG_COMMIT : std_logic_vector(31 downto 0) := x"00000018";
  constant C_REG_IMG_HEIGHT : std_logic_vector(31 downto 0) := x"0000001C";
  constant C_REG_IMG_WIDTH : std_logic_vector(31 downto 0) := x"00000020";
  constant C_REG_SOFT_RESET : std_logic_vector(31 downto 0) := x"00000024";
end package sobel_regs_pkg;
