library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
--
use std.textio.all;
--
use work.sobel_pkg.all;
--
library vunit_lib;
context vunit_lib.vunit_context;

entity kernel_tb is
    generic (
        runner_cfg : string;
        G_KERNEL   : natural := 0 -- 0/1 = sobel_2d/sobel_8d
    );
end;

architecture bench of kernel_tb is
    constant clk_period : time := 8 ns;
    -- Generics
    constant G_INPUT_DATA_WIDTH  : natural := 8;
    constant G_OUTPUT_DATA_WIDTH : natural := 12;
    -- Ports
    signal clk                : std_logic                                                                := '0';
    signal reset              : std_logic                                                                := '0';
    signal i_matrix_5x5_data  : t_array_of_array_of_slv(0 to 4)(0 to 4)(G_INPUT_DATA_WIDTH - 1 downto 0) := (others => (others => (others => '0')));
    signal i_matrix_5x5_valid : std_logic                                                                := '0';
    signal o_magnitude        : std_logic_vector(G_OUTPUT_DATA_WIDTH - 1 downto 0);
    signal o_dir              : std_logic_vector(2 downto 0);
    signal o_valid            : std_logic;
begin
    -- =============================================================================
    clk <= not clk after clk_period/2;
    -- =============================================================================
    gen_kernel : if G_KERNEL = 0 generate
        sobel_2d_inst : entity work.sobel_2d
            generic map(
                G_INPUT_DATA_WIDTH  => G_INPUT_DATA_WIDTH,
                G_OUTPUT_DATA_WIDTH => G_OUTPUT_DATA_WIDTH
            )
            port map
            (
                clk                => clk,
                reset              => reset,
                i_matrix_5x5_data  => i_matrix_5x5_data,
                i_matrix_5x5_valid => i_matrix_5x5_valid,
                o_magnitude        => o_magnitude,
                o_dir              => o_dir,
                o_valid            => o_valid
            );
    else generate
            sobel_8d_inst : entity work.sobel_8d
                generic map(
                    G_INPUT_DATA_WIDTH  => G_INPUT_DATA_WIDTH,
                    G_OUTPUT_DATA_WIDTH => G_OUTPUT_DATA_WIDTH
                )
                port map
                (
                    clk                => clk,
                    reset              => reset,
                    i_matrix_5x5_data  => i_matrix_5x5_data,
                    i_matrix_5x5_valid => i_matrix_5x5_valid,
                    o_magnitude        => o_magnitude,
                    o_dir              => o_dir,
                    o_valid            => o_valid
                );
        end generate;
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

            procedure drive_random(constant valid : std_logic) is
            begin
                for r in 0 to 4 loop
                    for c in 0 to 4 loop
                        uniform(v_s1, v_s2, v_r);
                        i_matrix_5x5_data(r)(c) <= std_logic_vector(to_unsigned(integer(floor(v_r * 256.0)), G_INPUT_DATA_WIDTH));
                    end loop;
                end loop;
                i_matrix_5x5_valid <= valid;
            end procedure;

            procedure stream(constant gap_pct : natural) is
                file v_file                       : text open read_mode is output_path(runner_cfg) & "/" & "input_data.txt";
                variable v_line                   : line;
                variable v_int                    : integer;
            begin
                while not endfile(v_file) loop
                    loop
                        -- force a gap
                        uniform(v_s1, v_s2, v_r);
                        exit when v_r * 100.0 >= real(gap_pct);
                        drive_random('0');
                        wait_clock(1);
                    end loop;
                    readline(v_file, v_line);
                    for r in 0 to 4 loop
                        for c in 0 to 4 loop
                            read(v_line, v_int);
                            i_matrix_5x5_data(r)(c) <= std_logic_vector(to_unsigned(v_int, G_INPUT_DATA_WIDTH));
                        end loop;
                    end loop;
                    i_matrix_5x5_valid <= '1';
                    wait_clock(1);
                end loop;
                i_matrix_5x5_valid <= '0';
            end procedure;
        begin
            test_runner_setup(runner, runner_cfg);
            wait_clock(2);
            if run("auto") then
                -- reset flushes 3 beats in flight
                for i in 1 to 3 loop
                    drive_random('1');
                    wait_clock(1);
                end loop;
                reset <= '1';
                wait_clock(1);
                i_matrix_5x5_valid <= '0';
                reset              <= '0';
                wait_clock(8);
                stream(0);
                stream(40);
                wait_clock(10);
            end if;
            test_runner_cleanup(runner);
        end process main;
        test_runner_watchdog(runner, 1 ms);
        -- =============================================================================
        p_write_output_file : process (clk)
            file v_write_file : text open write_mode is output_path(runner_cfg) & "/" & "output_data.txt";
            variable v_line   : line;
        begin
            if rising_edge(clk) then
                if o_valid = '1' then
                    write(v_line, to_integer(unsigned(o_magnitude)));
                    write(v_line, string'(" "));
                    write(v_line, to_integer(unsigned(o_dir)));
                    writeline(v_write_file, v_line);
                end if;
            end if;
        end process p_write_output_file;
        -- =============================================================================
    end;
