----------------------------------------------------------------------
-- Author:      Ludvig Snihs
-- Date:
-- Description: Sobel pipeline and post-processing.
----------------------------------------------------------------------
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
-- 
use work.sobel_pkg.all;
use work.sobel_config_pkg.all;
-- 
entity sobel_core is
    port (
        clk   : in std_logic;
        reset : in std_logic;
        -- Config
        i_pending_cfg       : in t_sobel_config;
        o_pending_cfg_ready : out std_logic;
        -- Pixels in
        s_axis_tdata  : in std_logic_vector(7 downto 0);
        s_axis_tvalid : in std_logic;
        s_axis_tlast  : in std_logic;
        s_axis_tready : out std_logic;
        -- Pixels out
        m_axis_tdata  : out std_logic_vector(7 downto 0);
        m_axis_tvalid : out std_logic;
        m_axis_tlast  : out std_logic;
        m_axis_tready : in std_logic;
        -- Status
        o_busy       : out std_logic;
        o_err_len    : out std_logic;
        o_frame_done : out std_logic;
        o_cycle_cnt  : out std_logic_vector(31 downto 0)

    );
end entity sobel_core;

architecture rtl of sobel_core is
    -------------------
    -- Constants
    -------------------
    -- kind of arbitrary, but 64 is ok given pipeline latency
    constant C_FIFO_DEPTH : natural := 64;
    -------------------
    -- Types
    -------------------
    type t_ctrl_state is (IDLE, RUN, DRAIN, FLUSH);

    -------------------
    -- Signals
    -------------------
    signal s_ctrl            : t_ctrl_state := IDLE;
    signal r_pixel_data      : std_logic_vector(7 downto 0);
    signal r_pixel_valid     : std_logic;
    signal r_current_cfg     : t_sobel_config := C_DEFAULT_SOBEL_CONFIG;
    signal w_pixel_valid_in  : std_logic;
    signal w_pixel_valid_out : std_logic;
    signal w_pixel_data_out  : std_logic_vector(8 downto 0);
    signal w_fifo_has_room   : std_logic;
    signal w_fifo_empty      : std_logic;
    signal w_flush_valid     : std_logic;
    signal w_fifo_count      : natural range 0 to C_FIFO_DEPTH;
    signal r_flush_count     : unsigned(r_current_cfg.img_width'length + 2 - 1 downto 0) := (others => '0');
    signal r_flush_len       : unsigned(r_current_cfg.img_width'length + 2 - 1 downto 0);
    signal r_frame_done      : std_logic            := '0';
    signal r_border_size     : unsigned(1 downto 0) := "01";
    -- pipeline
    signal w_line_buffer_a_data_out  : t_array_of_slv(0 to 2)(7 downto 0);
    signal w_line_buffer_b_data_out  : t_array_of_slv(0 to 4)(7 downto 0);
    signal w_line_buffer_a_valid_out : std_logic;
    signal w_line_buffer_b_valid_out : std_logic;
    signal w_window_5x5_data_out     : t_array_of_array_of_slv(0 to 4)(0 to 4)(7 downto 0);
    signal w_window_5x5_valid_out    : std_logic;
    signal w_sobel_2d_magnitude_out  : std_logic_vector(11 downto 0);
    signal w_sobel_2d_dir_out        : std_logic_vector(2 downto 0);
    signal w_sobel_2d_valid_out      : std_logic;
    signal w_sobel_8d_magnitude_out  : std_logic_vector(11 downto 0);
    signal w_sobel_8d_dir_out        : std_logic_vector(2 downto 0);
    signal w_sobel_8d_valid_out      : std_logic;
    signal w_sobel_magnitude_out     : std_logic_vector(11 downto 0);
    signal w_sobel_dir_out           : std_logic_vector(2 downto 0);
    signal w_sobel_valid_out         : std_logic;
    signal w_blur_data_out           : std_logic_vector(7 downto 0);
    signal w_blur_valid_out          : std_logic;
    -- output
    signal w_postproc_pixel_out    : std_logic_vector(7 downto 0);
    signal w_postproc_valid_out    : std_logic;
    signal w_sobel_clean_valid_out : std_logic;
    signal w_border                : std_logic;
    signal r_drop_count            : unsigned(r_flush_len'range)              := (others => '0');
    signal r_pending               : unsigned(r_flush_len'range)              := (others => '0');
    signal r_x                     : unsigned(r_current_cfg.img_width'range)  := (others => '0');
    signal r_y                     : unsigned(r_current_cfg.img_height'range) := (others => '0');
    signal r_fifo_wr_en            : std_logic                                := '0';
    signal r_fifo_wr_data          : std_logic_vector(8 downto 0)             := (others => '0'); -- tlast & pixel
    -- status
    signal r_cc_count : unsigned(31 downto 0)                    := (others => '0');
    signal r_x_in     : unsigned(r_current_cfg.img_width'range)  := (others => '0');
    signal r_y_in     : unsigned(r_current_cfg.img_height'range) := (others => '0');
    signal r_err_len  : std_logic                                := '0';
begin
    -- =============================================================================
    -- Combinatorial 
    w_fifo_has_room     <= '1' when w_fifo_count < C_FIFO_DEPTH/2 else '0';
    s_axis_tready       <= w_fifo_has_room when (s_ctrl = IDLE or s_ctrl = RUN) else '0';
    w_pixel_valid_in    <= s_axis_tvalid and s_axis_tready;
    w_flush_valid       <= w_fifo_has_room when s_ctrl = FLUSH else '0';
    m_axis_tvalid       <= not w_fifo_empty;
    w_pixel_valid_out   <= m_axis_tvalid and m_axis_tready; -- FIFO read enable
    o_pending_cfg_ready <= w_pixel_valid_in when s_ctrl = IDLE else '0';
    o_busy              <= '1' when (s_ctrl /= IDLE) else '0';
    o_frame_done        <= r_frame_done;
    o_cycle_cnt         <= std_logic_vector(r_cc_count);
    o_err_len           <= r_err_len;

    m_axis_tdata <= w_pixel_data_out(7 downto 0);
    m_axis_tlast <= w_pixel_data_out(8);
    -- =============================================================================
    p_control : process (clk)
    begin
        if rising_edge(clk) then
            -----------------
            -- default
            -----------------
            r_frame_done <= '0';

            -----------------
            -- flush len &
            -- border
            -----------------
            -- A center pixel in a 5x5 grid needs +2 pixels (columns) and +2 whole rows &
            -- the 3x3 blur needs +1 pixel and +1 whole row
            -- ... a flush pushes the last pixel out of the pipeline with 3W+3 pixels
            r_flush_len <= (
                shift_left(resize(unsigned(r_current_cfg.img_width), r_current_cfg.img_width'length + 2), 1) +
                resize(unsigned(r_current_cfg.img_width), r_current_cfg.img_width'length + 2)
                + 3
                );

            -- note: this little ""& trick is a shenanigan to create an array from std_logic 
            -- ... though in vhdl-2008 u can add unsigned+std_logics 
            r_border_size <= to_unsigned(1, r_border_size'length) + ("" & r_current_cfg.blur) + ("" & r_current_cfg.kernel);

            -----------------
            -- Fetch input
            -----------------
            r_pixel_data  <= s_axis_tdata;
            r_pixel_valid <= w_pixel_valid_in or w_flush_valid;

            -----------------
            -- Control FSM
            -----------------
            case s_ctrl is
                    ------------------------------------------------
                when IDLE                =>
                    r_flush_count <= (others => '0');
                    if (w_pixel_valid_in = '1') then
                        r_current_cfg <= i_pending_cfg;
                        s_ctrl        <= RUN;
                        if (s_axis_tlast = '1') then -- a 1-pixel frame??!?!
                            s_ctrl <= FLUSH;
                        end if;
                    end if;
                    ------------------------------------------------
                when RUN =>
                    if (w_pixel_valid_in = '1') and (s_axis_tlast = '1') then
                        s_ctrl <= FLUSH;
                    end if;
                    ------------------------------------------------
                when FLUSH =>
                    if (w_flush_valid = '1') then
                        r_flush_count <= r_flush_count + 1;
                        if (r_flush_count >= r_flush_len - 1) then
                            s_ctrl <= DRAIN;
                        end if;
                    end if;
                    ------------------------------------------------
                when DRAIN =>
                    if (w_pixel_valid_out = '1') and (m_axis_tlast = '1') then
                        r_frame_done <= '1';
                        s_ctrl       <= IDLE;
                    end if;
                    ------------------------------------------------
                when others =>
                    s_ctrl <= IDLE;
                    ------------------------------------------------
            end case;

            -- reset
            if (reset = '1') then
                s_ctrl        <= IDLE;
                r_pixel_valid <= '0';
            end if;
        end if;
    end process p_control;
    -- =============================================================================
    -- 3x line buffer
    line_buffer_a_inst : entity work.line_buffer
        generic map(
            G_DATA_DEPTH   => 2048,
            G_DATA_WIDTH   => 8,
            G_BUFFER_DEPTH => (3 - 1)
        )
        port map
        (
            clk           => clk,
            reset         => reset,
            i_line_width  => unsigned(r_current_cfg.img_width),
            i_pixel_data  => r_pixel_data,
            i_pixel_valid => r_pixel_valid,
            o_line_data   => w_line_buffer_a_data_out,
            o_line_valid  => w_line_buffer_a_valid_out
        );
    -- =============================================================================
    blur_3x3_inst : entity work.blur_3x3
        port map
        (
            clk            => clk,
            reset          => reset,
            i_enable       => r_current_cfg.blur,
            i_column_data  => w_line_buffer_a_data_out,
            i_column_valid => w_line_buffer_a_valid_out,
            o_pixel        => w_blur_data_out,
            o_valid        => w_blur_valid_out
        );
    -- =============================================================================
    -- 5x line buffer
    line_buffer_b_inst : entity work.line_buffer
        generic map(
            G_DATA_DEPTH   => 2048,
            G_DATA_WIDTH   => 8,
            G_BUFFER_DEPTH => (5 - 1)
        )
        port map
        (
            clk           => clk,
            reset         => reset,
            i_line_width  => unsigned(r_current_cfg.img_width),
            i_pixel_data  => w_blur_data_out,
            i_pixel_valid => w_blur_valid_out,
            o_line_data   => w_line_buffer_b_data_out,
            o_line_valid  => w_line_buffer_b_valid_out
        );
    -- =============================================================================
    window_5x5_inst : entity work.window_5x5
        generic map(
            G_DATA_WIDTH => 8
        )
        port map
        (
            clk                => clk,
            reset              => reset,
            i_column_data      => w_line_buffer_b_data_out,
            i_column_valid     => w_line_buffer_b_valid_out,
            o_window_5x5_data  => w_window_5x5_data_out,
            o_window_5x5_valid => w_window_5x5_valid_out
        );
    -- =============================================================================
    -- SOBEL 2-DIRECTIONAL
    sobel_2d_inst : entity work.sobel_2d
        generic map(
            G_INPUT_DATA_WIDTH  => 8,
            G_OUTPUT_DATA_WIDTH => 12
        )
        port map
        (
            clk                => clk,
            reset              => reset,
            i_matrix_5x5_data  => w_window_5x5_data_out,
            i_matrix_5x5_valid => w_window_5x5_valid_out,
            o_magnitude        => w_sobel_2d_magnitude_out,
            o_dir              => w_sobel_2d_dir_out,
            o_valid            => w_sobel_2d_valid_out
        );
    -- SOBEL 8-DIRECTIONAL
    sobel_8d_inst : entity work.sobel_8d
        generic map(
            G_INPUT_DATA_WIDTH  => 8,
            G_OUTPUT_DATA_WIDTH => 12
        )
        port map
        (
            clk                => clk,
            reset              => reset,
            i_matrix_5x5_data  => w_window_5x5_data_out,
            i_matrix_5x5_valid => w_window_5x5_valid_out,
            o_magnitude        => w_sobel_8d_magnitude_out,
            o_dir              => w_sobel_8d_dir_out,
            o_valid            => w_sobel_8d_valid_out
        );
    -- =============================================================================
    p_sobel_mux : process (all)
    begin
        if (r_current_cfg.kernel = '1') then
            w_sobel_magnitude_out <= w_sobel_8d_magnitude_out;
            w_sobel_dir_out       <= w_sobel_8d_dir_out;
            w_sobel_valid_out     <= w_sobel_8d_valid_out;
        else
            w_sobel_magnitude_out <= w_sobel_2d_magnitude_out;
            w_sobel_dir_out       <= w_sobel_2d_dir_out;
            w_sobel_valid_out     <= w_sobel_2d_valid_out;
        end if;
    end process p_sobel_mux;
    -- =============================================================================
    post_processing_inst : entity work.post_processing
        port map
        (
            clk          => clk,
            reset        => reset,
            i_threshold  => r_current_cfg.threshold,
            i_gain_shift => r_current_cfg.gain_shift,
            i_out_fmt    => r_current_cfg.out_fmt,
            i_magnitude  => w_sobel_magnitude_out,
            i_dir        => w_sobel_dir_out,
            i_valid      => w_sobel_valid_out,
            o_pixel      => w_postproc_pixel_out,
            o_valid      => w_postproc_valid_out
        );
    -- =============================================================================
    -- Dropping the first 3W + 3 results
    w_sobel_clean_valid_out <= w_postproc_valid_out when (r_drop_count >= r_flush_len) else '0';
    -- Border detect
    w_border <= '1' when (
        r_x < r_border_size) or
        (r_x >= unsigned(r_current_cfg.img_width) - r_border_size) or
        (r_y < r_border_size) or
        (r_y >= unsigned(r_current_cfg.img_height) - r_border_size) else '0';
    -- =============================================================================
    p_output : process (clk)
    begin
        if rising_edge(clk) then
            ---------------------
            -- Drop initial garbage pixels
            ---------------------
            if (w_postproc_valid_out = '1') and (r_drop_count < r_flush_len) then
                r_drop_count <= r_drop_count + 1;
            end if;

            ---------------------
            -- Track X & Y
            ---------------------
            if (w_sobel_clean_valid_out = '1') then
                r_x <= r_x + 1;
                if (r_x >= unsigned(r_current_cfg.img_width) - 1) then
                    r_x <= (others => '0');
                    r_y <= r_y + 1;
                    if (r_y >= unsigned(r_current_cfg.img_height) - 1) then
                        r_y <= (others => '0');
                    end if;
                end if;
            end if;
            if (s_ctrl = IDLE) then
                r_x          <= (others => '0');
                r_y          <= (others => '0');
                r_drop_count <= (others => '0');
            end if;

            ---------------------
            -- Track i/o pixels
            ---------------------
            if (w_pixel_valid_in = '1') and (w_sobel_clean_valid_out = '0') then
                r_pending <= r_pending + 1;
            elsif (w_pixel_valid_in = '0') and (w_sobel_clean_valid_out = '1') then
                r_pending <= r_pending - 1;
            end if;

            ---------------------
            -- FIFO WR
            ---------------------
            r_fifo_wr_en <= w_sobel_clean_valid_out;
            if (w_border = '1') then
                r_fifo_wr_data(7 downto 0) <= (others => '0');
            else
                r_fifo_wr_data(7 downto 0) <= w_postproc_pixel_out;
            end if;
            -- Set tlast
            if (r_pending = 1) then
                r_fifo_wr_data(8) <= '1';
            else
                r_fifo_wr_data(8) <= '0';
            end if;

            ---------------------
            -- Reset
            ---------------------
            if (reset = '1') then
                r_drop_count <= (others => '0');
                r_pending    <= (others => '0');
                r_fifo_wr_en <= '0';
            end if;
        end if;
    end process p_output;
    -- =============================================================================
    sync_standard_fifo_inst : entity work.sync_standard_fifo
        generic map(
            G_DATA_WIDTH => 8 + 1,
            G_DATA_DEPTH => C_FIFO_DEPTH
        )
        port map
        (
            clk       => clk,
            rst_sync  => reset,
            i_wr_en   => r_fifo_wr_en,
            i_wr_data => r_fifo_wr_data,
            o_full    => open,
            i_rd_en   => w_pixel_valid_out,
            o_rd_data => w_pixel_data_out,
            o_empty   => w_fifo_empty,
            o_count   => w_fifo_count
        );
    -- =============================================================================
    p_status : process (clk)
    begin
        if rising_edge(clk) then
            -----------------
            -- clk counter
            -----------------
            r_cc_count <= r_cc_count + 1;
            if (s_ctrl = IDLE) then
                r_cc_count <= (others => '0');
            end if;
            -----------------
            -- len error det
            -----------------
            r_err_len <= '0';
            -- track input image
            if (w_pixel_valid_in = '1') then
                r_x_in <= r_x_in + 1;
                if (r_x_in >= unsigned(r_current_cfg.img_width) - 1) then
                    r_x_in <= (others => '0');
                    r_y_in <= r_y_in + 1;
                end if;
                if (s_axis_tlast = '1') then
                    if (r_x_in /= unsigned(r_current_cfg.img_width) - 1) or
                        (r_y_in /= unsigned(r_current_cfg.img_height) - 1) then
                        r_err_len <= '1';
                    end if;
                    r_x_in <= (others => '0');
                    r_y_in <= (others => '0');
                end if;
            end if;

            -----------------
            -- reset
            -----------------
            if (reset = '1') then
                r_x_in <= (others => '0');
                r_y_in <= (others => '0');
                -- cc cnt cleared in IDLE
            end if;
        end if;
    end process p_status;
    -- =============================================================================
end architecture;