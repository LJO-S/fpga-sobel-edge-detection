----------------------------------------------------------------------
-- Author:      Ludvig Snihs
-- Date:
-- Description: BRAMs buffering serialized pixel stream from an image.
----------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
-- 
use work.sobel_pkg.all;
-- 

entity line_buffer is
    generic (
        G_DATA_DEPTH   : natural := 2048;
        G_DATA_WIDTH   : natural := 8;
        G_BUFFER_DEPTH : natural := 4
    );
    port (
        clk   : in std_logic;
        reset : in std_logic;
        -- Config
        i_line_width : in unsigned(integer(ceil(log2(real(G_DATA_DEPTH + 1)))) - 1 downto 0);
        -- Data
        i_pixel_data  : in std_logic_vector(G_DATA_WIDTH - 1 downto 0);
        i_pixel_valid : in std_logic;
        o_line_data   : out t_array_of_slv(0 to G_BUFFER_DEPTH)(G_DATA_WIDTH - 1 downto 0);
        o_line_valid  : out std_logic

    );
end entity line_buffer;

architecture rtl of line_buffer is
    -- Types

    -- Signals
    signal w_bram_cascade_buffer_io          : t_array_of_slv(0 to G_BUFFER_DEPTH)(G_DATA_WIDTH - 1 downto 0);
    signal r_buffer_en, r_buffer_en_d1       : std_logic                                                      := '0';
    signal r_buffer_addr, r_buffer_addr_d1   : unsigned(integer(ceil(log2(real(G_DATA_DEPTH)))) - 1 downto 0) := (others => '0');
    signal r_buffer_wdata, r_buffer_wdata_d1 : std_logic_vector(G_DATA_WIDTH - 1 downto 0)                    := (others => '0');
begin
    -- =============================================================================
    p_new_data : process (clk)
    begin
        if rising_edge(clk) then
            ---------------
            -- PIPE 0
            ---------------
            r_buffer_en    <= i_pixel_valid;
            r_buffer_wdata <= i_pixel_data;
            if (i_pixel_valid = '1') then
                r_buffer_addr <= r_buffer_addr + 1;
                if (r_buffer_addr >= i_line_width - 1) then
                    r_buffer_addr <= (others => '0');
                end if;
            end if;

            ---------------
            -- PIPE 1
            ---------------
            r_buffer_en_d1    <= r_buffer_en;
            r_buffer_addr_d1  <= r_buffer_addr;
            r_buffer_wdata_d1 <= r_buffer_wdata;

            -- Reset
            if (reset = '1') then
                r_buffer_en    <= '0';
                r_buffer_en_d1 <= '0';
                r_buffer_addr  <= (others => '0');
                -- note: dont care abt addr, it can be anywhere
            end if;
        end if;
    end process p_new_data;
    -- =============================================================================
    -- Connect
    w_bram_cascade_buffer_io(0) <= r_buffer_wdata_d1;
    o_line_data(0)              <= r_buffer_wdata_d1;
    o_line_valid                <= r_buffer_en_d1;
    -- =============================================================================
    g_cascade_bram : for i in 1 to G_BUFFER_DEPTH generate
        -- Output
        o_line_data(i) <= w_bram_cascade_buffer_io(i);
        -- BRAM (1cc read latency)
        generic_bram_inst : entity work.generic_bram
            generic map(
                G_DATA_WIDTH => G_DATA_WIDTH,
                G_DATA_DEPTH => G_DATA_DEPTH
            )
            port map
            (
                clk => clk,
                -- Wr
                i_we    => r_buffer_en_d1,
                i_wdata => w_bram_cascade_buffer_io(i - 1),
                i_waddr => std_logic_vector(r_buffer_addr_d1),
                -- Rd
                i_re     => r_buffer_en,
                i_raddr  => std_logic_vector(r_buffer_addr),
                o_rdata  => w_bram_cascade_buffer_io(i),
                o_rvalid => open
            );
    end generate;
    -- =============================================================================
end architecture;