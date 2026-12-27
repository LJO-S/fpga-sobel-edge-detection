library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
--
use std.textio.all;
--
use work.sobel_config_pkg.all;
--
library vunit_lib;
context vunit_lib.vunit_context;

entity sobel_core_tb is
    generic (
        runner_cfg : string
    );
end;

architecture bench of sobel_core_tb is
    constant clk_period : time := 8 ns;
    constant C_JUNK_CFG : t_sobel_config := (
        blur       => '1',
        kernel     => '1',
        threshold  => (others => '1'),
        gain_shift => (others => '1'),
        out_fmt    => '1',
        img_height => (others => '1'),
        img_width  => (others => '1')
    );
    -- Ports
    signal clk                 : std_logic                     := '0';
    signal reset               : std_logic                     := '0';
    signal i_pending_cfg       : t_sobel_config                := C_JUNK_CFG;
    signal o_pending_cfg_ready : std_logic;
    signal s_axis_tdata        : std_logic_vector(7 downto 0)  := (others => '0');
    signal s_axis_tvalid       : std_logic                     := '0';
    signal s_axis_tlast        : std_logic                     := '0';
    signal s_axis_tready       : std_logic;
    signal m_axis_tdata        : std_logic_vector(7 downto 0);
    signal m_axis_tvalid       : std_logic;
    signal m_axis_tlast        : std_logic;
    signal m_axis_tready       : std_logic                     := '0';
    signal o_busy              : std_logic;
    signal o_err_len           : std_logic;
    signal o_frame_done        : std_logic;
    signal o_cycle_cnt         : std_logic_vector(31 downto 0);
    -- TB-internal
    signal tb_stall_pct : natural   := 0;
    signal tb_hold      : std_logic := '0';
begin
    -- =============================================================================
    clk <= not clk after clk_period/2;
    -- =============================================================================
    sobel_core_inst : entity work.sobel_core
        port map
        (
            clk                 => clk,
            reset               => reset,
            i_pending_cfg       => i_pending_cfg,
            o_pending_cfg_ready => o_pending_cfg_ready,
            s_axis_tdata        => s_axis_tdata,
            s_axis_tvalid       => s_axis_tvalid,
            s_axis_tlast        => s_axis_tlast,
            s_axis_tready       => s_axis_tready,
            m_axis_tdata        => m_axis_tdata,
            m_axis_tvalid       => m_axis_tvalid,
            m_axis_tlast        => m_axis_tlast,
            m_axis_tready       => m_axis_tready,
            o_busy              => o_busy,
            o_err_len           => o_err_len,
            o_frame_done        => o_frame_done,
            o_cycle_cnt         => o_cycle_cnt
        );
    -- =============================================================================
    main : process
        variable v_s1, v_s2 : positive := 1;
        variable v_r        : real;

        procedure wait_clock(constant n : natural) is
        begin
            for i in 1 to n loop
                wait until rising_edge(clk);
            end loop;
        end procedure;

        procedure drive_junk is
        begin
            uniform(v_s1, v_s2, v_r);
            s_axis_tdata  <= std_logic_vector(to_unsigned(integer(floor(v_r * 256.0)), 8));
            s_axis_tvalid <= '0';
            s_axis_tlast  <= '1';
        end procedure;

        procedure stream is
            file v_frames_file : text open read_mode is output_path(runner_cfg) & "/" & "frames.txt";
            file v_pixel_file  : text open read_mode is output_path(runner_cfg) & "/" & "input_data.txt";
            variable v_line    : line;
            variable v_pixel   : integer;
            variable v_w, v_h, v_beats, v_gap, v_stall, v_hold, v_abort : integer;
            variable v_blur, v_kernel, v_out_fmt : std_logic;
            variable v_thr, v_gain : integer;
        begin
            while not endfile(v_frames_file) loop
                readline(v_frames_file, v_line);
                read(v_line, v_w);
                read(v_line, v_h);
                read(v_line, v_beats);
                read(v_line, v_gap);
                read(v_line, v_stall);
                read(v_line, v_hold);
                read(v_line, v_abort);
                read(v_line, v_blur);
                read(v_line, v_kernel);
                read(v_line, v_thr);
                read(v_line, v_gain);
                read(v_line, v_out_fmt);
                for i in 0 to v_beats - 1 loop
                    loop
                        uniform(v_s1, v_s2, v_r);
                        exit when v_r * 100.0 >= real(v_gap);
                        drive_junk;
                        wait_clock(1);
                    end loop;
                    readline(v_pixel_file, v_line);
                    read(v_line, v_pixel);
                    s_axis_tdata  <= std_logic_vector(to_unsigned(v_pixel, 8));
                    s_axis_tvalid <= '1';
                    if i = v_beats - 1 and v_abort /= 1 then
                        s_axis_tlast <= '1';
                    else
                        s_axis_tlast <= '0';
                    end if;
                    if i = 0 then
                        i_pending_cfg <= (
                            blur       => v_blur,
                            kernel     => v_kernel,
                            threshold  => std_logic_vector(to_unsigned(v_thr, 16)),
                            gain_shift => std_logic_vector(to_unsigned(v_gain, 4)),
                            out_fmt    => v_out_fmt,
                            img_height => std_logic_vector(to_unsigned(v_h, 12)),
                            img_width  => std_logic_vector(to_unsigned(v_w, 12))
                            );
                    end if;
                    loop
                        wait_clock(1);
                        exit when s_axis_tready = '1';
                    end loop;
                    assert (o_pending_cfg_ready = '1') = (i = 0)
                    report "o_pending_cfg_ready wrong at pixel " & integer'image(i) severity failure;
                    if i = 0 then
                        i_pending_cfg <= C_JUNK_CFG;
                        tb_stall_pct  <= v_stall;
                    end if;
                end loop;
                if v_hold > 0 or v_abort > 0 then
                    s_axis_tvalid <= '0';
                end if;
                if v_hold > 0 then
                    tb_hold <= '1';
                end if;
                if v_abort > 0 then
                    reset <= '1';
                    wait_clock(1);
                    reset <= '0';
                end if;
                if v_hold > 0 then
                    wait_clock(v_hold);
                    tb_hold <= '0';
                end if;
            end loop;
            s_axis_tvalid <= '0';
            wait_clock(1);
            while o_busy = '1' loop
                wait_clock(1);
            end loop;
            wait_clock(10);
        end procedure;
    begin
        test_runner_setup(runner, runner_cfg);
        wait_clock(4);
        while test_suite loop
            if run("auto") then
                stream;
            elsif run("image") then
                stream;
            end if;
        end loop;
        test_runner_cleanup(runner);
    end process main;
    test_runner_watchdog(runner, 20 ms);
    -- =============================================================================
    p_m_axis_tready : process (clk)
        variable v_s1, v_s2 : positive := 7;
        variable v_r        : real;
    begin
        if rising_edge(clk) then
            uniform(v_s1, v_s2, v_r);
            if tb_hold = '1' or v_r * 100.0 < real(tb_stall_pct) then
                m_axis_tready <= '0';
            else
                m_axis_tready <= '1';
            end if;
        end if;
    end process p_m_axis_tready;
    -- =============================================================================
    p_write_output_file : process (clk)
        file v_write_file : text open write_mode is output_path(runner_cfg) & "/" & "output_data.txt";
        variable v_line   : line;
        variable v_err    : natural := 0;
    begin
        if rising_edge(clk) then
            if o_err_len = '1' then
                v_err := v_err + 1;
            end if;
            if m_axis_tvalid = '1' and m_axis_tready = '1' then
                write(v_line, 0);
                write(v_line, string'(" "));
                write(v_line, to_integer(unsigned(m_axis_tdata)));
                write(v_line, string'(" "));
                write(v_line, to_integer(unsigned'("" & m_axis_tlast)));
                writeline(v_write_file, v_line);
            end if;
            if o_frame_done = '1' then
                write(v_line, 1);
                write(v_line, string'(" "));
                write(v_line, v_err);
                write(v_line, string'(" "));
                write(v_line, to_integer(unsigned(o_cycle_cnt)));
                writeline(v_write_file, v_line);
                v_err := 0;
            end if;
            if reset = '1' then
                write(v_line, string'("2 0 0"));
                writeline(v_write_file, v_line);
                v_err := 0;
            end if;
        end if;
    end process p_write_output_file;
    -- =============================================================================
end;
