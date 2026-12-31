library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
--
use std.textio.all;
--
use work.sobel_config_pkg.all;
use work.sobel_regs_pkg.all;
--
library vunit_lib;
context vunit_lib.vunit_context;

entity sobel_top_tb is
    generic (
        runner_cfg : string
    );
end;

architecture bench of sobel_top_tb is
    constant clk_period : time := 8 ns;
    -- Ports
    signal aclk          : std_logic                    := '0';
    signal aresetn       : std_logic                    := '0';
    signal s_axi_araddr  : std_logic_vector(7 downto 0) := (others => '0');
    signal s_axi_arprot  : std_logic_vector(2 downto 0) := (others => '0');
    signal s_axi_arvalid : std_logic                    := '0';
    signal s_axi_arready : std_logic;
    signal s_axi_rdata   : std_logic_vector(31 downto 0);
    signal s_axi_rvalid  : std_logic;
    signal s_axi_rresp   : std_logic_vector(1 downto 0);
    signal s_axi_rready  : std_logic                    := '0';
    signal s_axi_awaddr  : std_logic_vector(7 downto 0) := (others => '0');
    signal s_axi_awprot  : std_logic_vector(2 downto 0) := (others => '0');
    signal s_axi_awvalid : std_logic                    := '0';
    signal s_axi_awready : std_logic;
    signal s_axi_wdata   : std_logic_vector(31 downto 0) := (others => '0');
    signal s_axi_wstrb   : std_logic_vector(3 downto 0)  := (others => '1');
    signal s_axi_wvalid  : std_logic                     := '0';
    signal s_axi_wready  : std_logic;
    signal s_axi_bresp   : std_logic_vector(1 downto 0);
    signal s_axi_bvalid  : std_logic;
    signal s_axi_bready  : std_logic                    := '0';
    signal s_axis_tdata  : std_logic_vector(7 downto 0) := (others => '0');
    signal s_axis_tvalid : std_logic                    := '0';
    signal s_axis_tlast  : std_logic                    := '0';
    signal s_axis_tready : std_logic;
    signal m_axis_tdata  : std_logic_vector(7 downto 0);
    signal m_axis_tvalid : std_logic;
    signal m_axis_tlast  : std_logic;
    signal m_axis_tready : std_logic := '0';
    -- TB-internal
    signal tb_stall_pct : natural := 0;
    signal tb_end_kind  : natural := 0; -- 1/2  = frame done/aborted
    signal tb_err_len   : natural := 0;
    signal tb_cycles    : natural := 0;
begin
    -- =============================================================================
    aclk <= not aclk after clk_period/2;
    -- =============================================================================
    sobel_top_inst : entity work.sobel_top
        port map
        (
            aclk          => aclk,
            aresetn       => aresetn,
            s_axi_araddr  => s_axi_araddr,
            s_axi_arprot  => s_axi_arprot,
            s_axi_arvalid => s_axi_arvalid,
            s_axi_arready => s_axi_arready,
            s_axi_rdata   => s_axi_rdata,
            s_axi_rvalid  => s_axi_rvalid,
            s_axi_rresp   => s_axi_rresp,
            s_axi_rready  => s_axi_rready,
            s_axi_awaddr  => s_axi_awaddr,
            s_axi_awprot  => s_axi_awprot,
            s_axi_awvalid => s_axi_awvalid,
            s_axi_awready => s_axi_awready,
            s_axi_wdata   => s_axi_wdata,
            s_axi_wstrb   => s_axi_wstrb,
            s_axi_wvalid  => s_axi_wvalid,
            s_axi_wready  => s_axi_wready,
            s_axi_bresp   => s_axi_bresp,
            s_axi_bvalid  => s_axi_bvalid,
            s_axi_bready  => s_axi_bready,
            s_axis_tdata  => s_axis_tdata,
            s_axis_tvalid => s_axis_tvalid,
            s_axis_tlast  => s_axis_tlast,
            s_axis_tready => s_axis_tready,
            m_axis_tdata  => m_axis_tdata,
            m_axis_tvalid => m_axis_tvalid,
            m_axis_tlast  => m_axis_tlast,
            m_axis_tready => m_axis_tready
        );
    -- =============================================================================
    main : process
        type t_frame is record
            beats : natural;
            gap   : natural;
            stall : natural;
            abort : natural;
            cfg   : t_sobel_config;
        end record;

        file v_frames_file  : text;
        file v_pixel_file   : text;
        variable v_frame    : t_frame;
        variable v_s1, v_s2 : positive := 1;
        variable v_r        : real;

        procedure wait_clock(constant n : natural) is
        begin
            for i in 1 to n loop
                wait until rising_edge(aclk);
            end loop;
        end procedure;
        ----------------
        -- AXI4-Lite
        ----------------
        procedure axi_write(addr : in std_logic_vector(31 downto 0); data : in std_logic_vector) is
        begin
            s_axi_awaddr  <= addr(s_axi_awaddr'range);
            s_axi_wdata   <= std_logic_vector(resize(unsigned(data), 32));
            s_axi_awvalid <= '1';
            s_axi_wvalid  <= '1';
            s_axi_bready  <= '1';
            wait until rising_edge(aclk) and s_axi_awready = '1' and s_axi_wready = '1';
            s_axi_awvalid <= '0';
            s_axi_wvalid  <= '0';
            wait until rising_edge(aclk) and s_axi_bvalid = '1';
            s_axi_bready <= '0';
            check(s_axi_bresp = "00", "BRESP not OKAY");
        end procedure;

        procedure axi_read(addr : in std_logic_vector(31 downto 0); data : out std_logic_vector(31 downto 0)) is
        begin
            s_axi_araddr  <= addr(s_axi_araddr'range);
            s_axi_arvalid <= '1';
            s_axi_rready  <= '1';
            wait until rising_edge(aclk) and s_axi_arready = '1';
            s_axi_arvalid <= '0';
            wait until rising_edge(aclk) and s_axi_rvalid = '1';
            s_axi_rready <= '0';
            data := s_axi_rdata;
            check(s_axi_rresp = "00", "RRESP not OKAY");
        end procedure;

        procedure check_status(busy, err_len, cfg_pending : in std_logic; msg : in string) is
            variable v_data, v_exp : std_logic_vector(31 downto 0) := (others => '0');
        begin
            v_exp(C_STATUS_BUSY_POS)        := busy;
            v_exp(C_STATUS_ERR_LEN_POS)     := err_len;
            v_exp(C_STATUS_CFG_PENDING_POS) := cfg_pending;
            axi_read(C_REG_STATUS, v_data);
            check_equal(v_data, v_exp, "STATUS " & msg);
        end procedure;

        procedure check_frame_count(n : in natural) is
            variable v_data               : std_logic_vector(31 downto 0);
        begin
            axi_read(C_REG_FRAME_COUNT, v_data);
            check_equal(unsigned(v_data), n, "FRAME_COUNT");
        end procedure;

        procedure commit_cfg is
        begin
            axi_write(C_REG_BLUR, "" & v_frame.cfg.blur);
            axi_write(C_REG_KERNEL, "" & v_frame.cfg.kernel);
            axi_write(C_REG_THRESHOLD, v_frame.cfg.threshold);
            axi_write(C_REG_GAIN_SHIFT, v_frame.cfg.gain_shift);
            axi_write(C_REG_OUT_FMT, "" & v_frame.cfg.out_fmt);
            axi_write(C_REG_IMG_HEIGHT, v_frame.cfg.img_height);
            axi_write(C_REG_IMG_WIDTH, v_frame.cfg.img_width);
            axi_write(C_REG_COMMIT, "1");
        end procedure;
        ----------------
        -- Frames
        ----------------
        procedure next_frame is
            variable v_line                          : line;
            variable v_w, v_h, v_hold, v_thr, v_gain : integer;
        begin
            readline(v_frames_file, v_line);
            read(v_line, v_w);
            read(v_line, v_h);
            read(v_line, v_frame.beats);
            read(v_line, v_frame.gap);
            read(v_line, v_frame.stall);
            read(v_line, v_hold); -- unused
            read(v_line, v_frame.abort);
            read(v_line, v_frame.cfg.blur);
            read(v_line, v_frame.cfg.kernel);
            read(v_line, v_thr);
            read(v_line, v_gain);
            read(v_line, v_frame.cfg.out_fmt);
            v_frame.cfg.threshold  := std_logic_vector(to_unsigned(v_thr, 16));
            v_frame.cfg.gain_shift := std_logic_vector(to_unsigned(v_gain, 4));
            v_frame.cfg.img_height := std_logic_vector(to_unsigned(v_h, 12));
            v_frame.cfg.img_width  := std_logic_vector(to_unsigned(v_w, 12));
        end procedure;

        procedure send(f : in t_frame; first, last : in natural) is
            variable v_line  : line;
            variable v_pixel : integer;
        begin
            tb_stall_pct <= f.stall;
            for i in first to last loop
                loop
                    uniform(v_s1, v_s2, v_r);
                    exit when v_r * 100.0 >= real(f.gap);
                    s_axis_tvalid <= '0';
                    wait_clock(1);
                end loop;
                readline(v_pixel_file, v_line);
                read(v_line, v_pixel);
                s_axis_tdata  <= std_logic_vector(to_unsigned(v_pixel, 8));
                s_axis_tvalid <= '1';
                s_axis_tlast  <= '1' when i = f.beats - 1 and f.abort = 0 else '0';
                wait until rising_edge(aclk) and s_axis_tready = '1';
            end loop;
            s_axis_tvalid <= '0';
        end procedure;

        procedure send is
        begin
            send(v_frame, 0, v_frame.beats - 1);
        end procedure;

        procedure log_end(kind : in natural) is
        begin
            tb_end_kind <= kind;
            wait_clock(1);
            tb_end_kind <= 0;
            wait_clock(1);
        end procedure;

        procedure end_frame is
            variable v_data : std_logic_vector(31 downto 0);
        begin
            loop
                axi_read(C_REG_STATUS, v_data);
                exit when v_data(C_STATUS_BUSY_POS) = '0';
            end loop;
            tb_err_len <= to_integer(unsigned'("" & v_data(C_STATUS_ERR_LEN_POS)));
            axi_read(C_REG_CYCLE_COUNT, v_data);
            tb_cycles <= to_integer(unsigned(v_data));
            log_end(1);
        end procedure;

        variable v_torn : t_frame;
    begin
        test_runner_setup(runner, runner_cfg);
        file_open(v_frames_file, output_path(runner_cfg) & "/" & "frames.txt", read_mode);
        file_open(v_pixel_file, output_path(runner_cfg) & "/" & "input_data.txt", read_mode);
        wait_clock(4);
        aresetn <= '1';
        wait_clock(4);
        if run("auto") then
            info("Config and commit");
            next_frame;
            commit_cfg;
            check_status('0', '0', '1', "after commit");
            send;
            end_frame;
            check_status('0', '0', '0', "after frame");
            check_frame_count(1);

            info("Commit mid-frame");
            next_frame;
            commit_cfg;
            v_torn := v_frame;
            send(v_torn, 0, v_torn.beats/2);
            next_frame;
            commit_cfg;
            check_status('1', '0', '1', "mid-frame commit");
            send(v_torn, v_torn.beats/2 + 1, v_torn.beats - 1);
            end_frame;
            check_status('0', '0', '1', "before new config");
            send;
            end_frame;
            check_frame_count(3);

            info("Soft reset mid-frame");
            next_frame;
            commit_cfg;
            send;
            axi_write(C_REG_SOFT_RESET, "1");
            check_status('0', '0', '0', "after soft reset");
            log_end(2);
            next_frame; -- same config, not written again
            send;
            end_frame;
            check_frame_count(4);

            info("Wrong length");
            next_frame;
            commit_cfg;
            send;
            end_frame;
            next_frame;
            send(v_frame, 0, v_frame.beats/2);
            check_status('1', '1', '0', "err_len is sticky");
            axi_write(C_REG_STATUS, std_logic_vector(to_unsigned(2 ** C_STATUS_ERR_LEN_POS, 32)));
            send(v_frame, v_frame.beats/2 + 1, v_frame.beats - 1);
            end_frame;
            check_frame_count(6);

            info("Hard reset mid-frame");
            next_frame;
            commit_cfg;
            send;
            aresetn <= '0';
            wait_clock(1);
            aresetn <= '1';
            check_status('0', '0', '0', "after hard reset");
            check_frame_count(0);
            log_end(2);
            next_frame;
            commit_cfg;
            send;
            end_frame;
            check_frame_count(1);
        end if;
        test_runner_cleanup(runner);
    end process main;
    test_runner_watchdog(runner, 1 ms);
    -- =============================================================================
    p_m_axis_tready : process (aclk)
        variable v_s1, v_s2 : positive := 7;
        variable v_r        : real;
    begin
        if rising_edge(aclk) then
            uniform(v_s1, v_s2, v_r);
            m_axis_tready <= '1' when v_r * 100.0 >= real(tb_stall_pct) else '0';
        end if;
    end process p_m_axis_tready;
    -- =============================================================================
    p_write_output_file : process (aclk)
        file v_write_file : text open write_mode is output_path(runner_cfg) & "/" & "output_data.txt";
        variable v_line   : line;

        procedure write_row(a, b, c : in integer) is
        begin
            write(v_line, integer'image(a) & " " & integer'image(b) & " " & integer'image(c));
            writeline(v_write_file, v_line);
        end procedure;
    begin
        if rising_edge(aclk) then
            if m_axis_tvalid = '1' and m_axis_tready = '1' then
                write_row(0, to_integer(unsigned(m_axis_tdata)), to_integer(unsigned'("" & m_axis_tlast)));
            end if;
            if tb_end_kind /= 0 then
                write_row(tb_end_kind, tb_err_len, tb_cycles);
            end if;
        end if;
    end process p_write_output_file;
    -- =============================================================================
end;
