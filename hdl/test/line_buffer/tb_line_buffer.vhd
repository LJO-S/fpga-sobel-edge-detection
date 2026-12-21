library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
--
use work.sobel_pkg.all;
--
library vunit_lib;
context vunit_lib.vunit_context;

entity line_buffer_tb is
    generic (
        runner_cfg     : string;
        G_BUFFER_DEPTH : natural := 4
    );
end;

architecture bench of line_buffer_tb is
    constant clk_period : time := 8 ns;
    -- Generics
    constant G_DATA_DEPTH : natural := 2048;
    constant G_DATA_WIDTH : natural := 8;
    constant C_HIST_SIZE  : natural := (G_BUFFER_DEPTH + 1) * G_DATA_DEPTH + 64;
    -- Ports
    signal clk           : std_logic                                                          := '0';
    signal reset         : std_logic                                                          := '0';
    signal i_line_width  : unsigned(integer(ceil(log2(real(G_DATA_DEPTH + 1)))) - 1 downto 0) := (others => '0');
    signal i_pixel_data  : std_logic_vector(G_DATA_WIDTH - 1 downto 0)                        := (others => '0');
    signal i_pixel_valid : std_logic                                                          := '0';
    signal o_line_data   : t_array_of_slv(0 to G_BUFFER_DEPTH)(G_DATA_WIDTH - 1 downto 0);
    signal o_line_valid  : std_logic;
    -- TB-internal
    signal tb_frame_id : integer := 0;
    signal tb_in_cnt   : integer := 0;
    signal tb_out_cnt  : integer := 0;
    signal tb_deep_cnt : integer := 0;
begin
    -- ==========================================================================
    clk <= not clk after clk_period/2;
    -- ==========================================================================
    line_buffer_inst : entity work.line_buffer
        generic map(
            G_DATA_DEPTH   => G_DATA_DEPTH,
            G_DATA_WIDTH   => G_DATA_WIDTH,
            G_BUFFER_DEPTH => G_BUFFER_DEPTH
        )
        port map
        (
            clk           => clk,
            reset         => reset,
            i_line_width  => i_line_width,
            i_pixel_data  => i_pixel_data,
            i_pixel_valid => i_pixel_valid,
            o_line_data   => o_line_data,
            o_line_valid  => o_line_valid
        );
    -- ==========================================================================
    main : process
        variable v_s1, v_s2 : positive := 1;
        variable v_r        : real;
        variable v_frame    : integer := 0;
        variable v_gap      : boolean;

        procedure wait_clock(constant n : natural) is
        begin
            for i in 1 to n loop
                wait until rising_edge(clk);
            end loop;
        end procedure;

        procedure start_frame(constant w : natural) is
        begin
            v_frame := v_frame + 1;
            tb_frame_id  <= v_frame;
            i_line_width <= to_unsigned(w, i_line_width'length);
        end procedure;

        procedure stream(constant n : natural; constant gap_pct : natural) is
            variable v_cnt : natural := 0;
        begin
            while v_cnt < n loop
                uniform(v_s1, v_s2, v_r);
                v_gap := v_r * 100.0 < real(gap_pct);
                uniform(v_s1, v_s2, v_r);
                i_pixel_data <= std_logic_vector(to_unsigned(integer(floor(v_r * 256.0)), G_DATA_WIDTH));
                if v_gap then
                    i_pixel_valid <= '0';
                else
                    i_pixel_valid <= '1';
                    v_cnt := v_cnt + 1;
                end if;
                wait_clock(1);
            end loop;
        end procedure;

        procedure drain_and_check is
        begin
            i_pixel_valid <= '0';
            wait_clock(6);
            check_equal(tb_out_cnt, tb_in_cnt, "output beat count");
            check_true(tb_deep_cnt > 0, "deepest tap never checked");
        end procedure;

        procedure send_frame(constant w, rows, gap_pct : natural) is
        begin
            start_frame(w);
            stream(w * rows, gap_pct);
            drain_and_check;
        end procedure;
    begin
        test_runner_setup(runner, runner_cfg);
        wait_clock(4);
        while test_suite loop
            if run("basic") then
                send_frame(8, G_BUFFER_DEPTH + 3, 0);
                send_frame(8, G_BUFFER_DEPTH + 3, 40);
            elsif run("widths") then
                send_frame(8, G_BUFFER_DEPTH + 2, 40);
                send_frame(960, G_BUFFER_DEPTH + 2, 40);
                send_frame(G_DATA_DEPTH, G_BUFFER_DEPTH + 2, 40);
                send_frame(960, G_BUFFER_DEPTH + 2, 40);
                send_frame(8, G_BUFFER_DEPTH + 2, 40);
                send_frame(G_DATA_DEPTH, G_BUFFER_DEPTH + 2, 40);
                send_frame(8, G_BUFFER_DEPTH + 2, 40);
                -- partial row leaves addr >= next W
                start_frame(960);
                stream(500, 40);
                i_pixel_valid <= '0';
                wait_clock(6);
                send_frame(8, G_BUFFER_DEPTH + 2, 40);
            elsif run("reset") then
                start_frame(8);
                stream(8 * (G_BUFFER_DEPTH + 2) + 5, 0);
                i_pixel_valid <= '0';
                reset         <= '1';
                wait_clock(1);
                reset <= '0';
                wait_clock(8);
                send_frame(8, G_BUFFER_DEPTH + 3, 0);
                start_frame(8);
                stream(8 * (G_BUFFER_DEPTH + 1) + 3, 0);
                reset <= '1';
                stream(3, 0);
                reset <= '0';
                send_frame(8, G_BUFFER_DEPTH + 3, 0);
            end if;
        end loop;
        test_runner_cleanup(runner);
    end process main;
    test_runner_watchdog(runner, 20 ms);
    -- ==========================================================================
    p_checker : process (clk)
        variable v_hist     : t_array_of_slv(0 to C_HIST_SIZE - 1)(G_DATA_WIDTH - 1 downto 0) := (others => (others => '0'));
        variable v_in_cnt   : natural                                                         := 0;
        variable v_out_cnt  : natural                                                         := 0;
        variable v_deep_cnt : natural                                                         := 0;
        variable v_frame    : integer                                                         := 0;
        variable v_w        : natural;
        variable v_v1, v_v2 : std_logic := '0';
    begin
        if rising_edge(clk) then
            if tb_frame_id /= v_frame then
                v_frame    := tb_frame_id;
                v_in_cnt   := 0;
                v_out_cnt  := 0;
                v_deep_cnt := 0;
            end if;
            v_w := to_integer(i_line_width);
            check_equal(o_line_valid, v_v2, "o_line_valid vs 2-stage model");
            if o_line_valid = '1' then
                for k in 0 to G_BUFFER_DEPTH loop
                    if v_out_cnt >= k * v_w then
                        check_equal(o_line_data(k), v_hist((v_out_cnt - k * v_w) mod C_HIST_SIZE),
                        "tap " & integer'image(k) & " beat " & integer'image(v_out_cnt) & " W " & integer'image(v_w));
                        if k = G_BUFFER_DEPTH then
                            v_deep_cnt := v_deep_cnt + 1;
                        end if;
                    end if;
                end loop;
                v_out_cnt := v_out_cnt + 1;
            end if;
            if reset = '0' and i_pixel_valid = '1' then
                v_hist(v_in_cnt mod C_HIST_SIZE) := i_pixel_data;
                v_in_cnt                         := v_in_cnt + 1;
            end if;
            if reset = '1' then
                v_v1 := '0';
                v_v2 := '0';
            else
                v_v2 := v_v1;
                v_v1 := i_pixel_valid;
            end if;
            tb_in_cnt   <= v_in_cnt;
            tb_out_cnt  <= v_out_cnt;
            tb_deep_cnt <= v_deep_cnt;
        end if;
    end process p_checker;
    -- ==========================================================================
end;
