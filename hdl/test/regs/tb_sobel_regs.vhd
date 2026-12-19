
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use ieee.math_real.all;
use std.textio.all;
--
use work.sobel_config_pkg.all;
use work.sobel_regs_pkg.all;
--
library vunit_lib;
context vunit_lib.vunit_context;

entity sobel_regs_tb is
    generic (
        runner_cfg : string
    );
end;

architecture bench of sobel_regs_tb is
    -- Clock period
    constant C_TIMEOUT  : time := 1 us;
    constant clk_period : time := 8 ns;
    -- Generics
    -- Ports
    signal s_axi_aclk          : std_logic := '0';
    signal s_axi_aresetn       : std_logic := '1';
    signal s_axi_araddr        : std_logic_vector(7 downto 0);
    signal s_axi_arprot        : std_logic_vector(2 downto 0);
    signal s_axi_arvalid       : std_logic;
    signal s_axi_arready       : std_logic;
    signal s_axi_rdata         : std_logic_vector(31 downto 0);
    signal s_axi_rvalid        : std_logic;
    signal s_axi_rresp         : std_logic_vector(1 downto 0);
    signal s_axi_rready        : std_logic;
    signal s_axi_awaddr        : std_logic_vector(7 downto 0);
    signal s_axi_awprot        : std_logic_vector(2 downto 0);
    signal s_axi_awvalid       : std_logic;
    signal s_axi_awready       : std_logic;
    signal s_axi_wdata         : std_logic_vector(31 downto 0);
    signal s_axi_wstrb         : std_logic_vector(3 downto 0);
    signal s_axi_wvalid        : std_logic;
    signal s_axi_wready        : std_logic;
    signal s_axi_bresp         : std_logic_vector(1 downto 0);
    signal s_axi_bvalid        : std_logic;
    signal s_axi_bready        : std_logic;
    signal o_pending_cfg       : t_sobel_config;
    signal o_pending_cfg_valid : std_logic;
    signal i_pending_cfg_ready : std_logic;
    signal o_soft_reset        : std_logic;
    signal i_busy              : std_logic;
    signal i_err_len           : std_logic;
    signal i_frame_done        : std_logic;
    signal i_cycle_cnt         : std_logic_vector(31 downto 0);
    -- TB-internal
    signal tb_soft_reset_cnt : integer := 0;
    -- pulse driver handshake (main -> driver flags, driver -> main done)
    signal tb_arm_ready   : std_logic                    := '0';
    signal tb_arm_err     : std_logic                    := '0';
    signal tb_pulse_ready : std_logic                    := '0';
    signal tb_pulse_err   : std_logic                    := '0';
    signal tb_arm_addr    : std_logic_vector(7 downto 0) := (others => '0');
    signal tb_drv_done    : std_logic                    := '0';
begin
    -- ==========================================================================
    s_axi_aclk <= not s_axi_aclk after clk_period/2;
    -- ==========================================================================
    sobel_regs_inst : entity work.sobel_regs
        port map
        (
            s_axi_aclk          => s_axi_aclk,
            s_axi_aresetn       => s_axi_aresetn,
            s_axi_araddr        => s_axi_araddr,
            s_axi_arprot        => s_axi_arprot,
            s_axi_arvalid       => s_axi_arvalid,
            s_axi_arready       => s_axi_arready,
            s_axi_rdata         => s_axi_rdata,
            s_axi_rvalid        => s_axi_rvalid,
            s_axi_rresp         => s_axi_rresp,
            s_axi_rready        => s_axi_rready,
            s_axi_awaddr        => s_axi_awaddr,
            s_axi_awprot        => s_axi_awprot,
            s_axi_awvalid       => s_axi_awvalid,
            s_axi_awready       => s_axi_awready,
            s_axi_wdata         => s_axi_wdata,
            s_axi_wstrb         => s_axi_wstrb,
            s_axi_wvalid        => s_axi_wvalid,
            s_axi_wready        => s_axi_wready,
            s_axi_bresp         => s_axi_bresp,
            s_axi_bvalid        => s_axi_bvalid,
            s_axi_bready        => s_axi_bready,
            o_pending_cfg       => o_pending_cfg,
            o_pending_cfg_valid => o_pending_cfg_valid,
            i_pending_cfg_ready => i_pending_cfg_ready,
            o_soft_reset        => o_soft_reset,
            i_busy              => i_busy,
            i_err_len           => i_err_len,
            i_frame_done        => i_frame_done,
            i_cycle_cnt         => i_cycle_cnt
        );
    -- ==========================================================================
    test_runner_watchdog(runner, 100 us);
    -- ==========================================================================
    -- Counts clock cycles with o_soft_reset HI
    p_soft_reset_mon : process (s_axi_aclk)
    begin
        if rising_edge(s_axi_aclk) then
            if (o_soft_reset = '1') then
                tb_soft_reset_cnt <= tb_soft_reset_cnt + 1;
            end if;
        end if;
    end process p_soft_reset_mon;
    -- ==========================================================================
    -- Sole driver of i_pending_cfg_ready / i_err_len.
    --  tb_arm_*   : 1-clk pulse high at the edge where the pending AXI write lands
    --  tb_pulse_* : plain 1-clk pulse
    p_pulse_drv : process
    begin
        i_pending_cfg_ready <= '0';
        i_err_len           <= '0';
        tb_drv_done         <= '0';
        loop
            wait until tb_arm_ready = '1' or tb_arm_err = '1' or tb_pulse_ready = '1' or tb_pulse_err = '1';
            if (tb_arm_ready = '1' or tb_arm_err = '1') then
                -- awready/wready high 1 clk; write lands at the NEXT edge
                wait until s_axi_awready = '1' for C_TIMEOUT;
                assert s_axi_awready = '1' report "p_pulse_drv: AWREADY never came" severity failure;
                if (tb_arm_ready = '1') then
                    i_pending_cfg_ready <= '1';
                else
                    i_err_len <= '1';
                end if;
                wait until rising_edge(s_axi_aclk);
                -- non-vacuity: pulse really coincides with the landing edge
                check(
                (s_axi_awready = '1') and (s_axi_awvalid = '1') and (s_axi_wvalid = '1') and
                (s_axi_awaddr = tb_arm_addr),
                "Aligned pulse missed the write landing edge"
                );
                check(
                (i_pending_cfg_ready = '1') or (i_err_len = '1'),
                "Aligned pulse not high at the write landing edge"
                );
            else
                wait until rising_edge(s_axi_aclk);
                if (tb_pulse_ready = '1') then
                    i_pending_cfg_ready <= '1';
                else
                    i_err_len <= '1';
                end if;
                wait until rising_edge(s_axi_aclk);
            end if;
            i_pending_cfg_ready <= '0';
            i_err_len           <= '0';
            tb_drv_done         <= '1';
            wait until tb_arm_ready = '0' and tb_arm_err = '0' and tb_pulse_ready = '0' and tb_pulse_err = '0';
            tb_drv_done <= '0';
        end loop;
    end process p_pulse_drv;
    -- ==========================================================================
    main : process

        variable v_seed1, v_seed2 : positive := 999;
        impure function f_rand_int(
            min_val : integer := 0;
            max_val : integer := 10
        ) return integer is
            variable v_rand_f : real;
        begin
            uniform(v_seed1, v_seed2, v_rand_f);
            return min_val + integer(round(v_rand_f * real(max_val - min_val)));
        end function;

        procedure wait_clock (
            signal clk : std_logic;
            clk_ticks  : integer := 1
        ) is
        begin
            for i in 0 to clk_ticks - 1 loop
                wait until rising_edge(clk);
            end loop;
        end procedure;
        procedure axi_init is
        begin
            s_axi_araddr  <= (others => '0');
            s_axi_arprot  <= (others => '0');
            s_axi_arvalid <= '0';
            s_axi_rready  <= '0';
            s_axi_awaddr  <= (others => '0');
            s_axi_awprot  <= (others => '0');
            s_axi_awvalid <= '0';
            s_axi_wdata   <= (others => '0');
            s_axi_wstrb   <= (others => '0');
            s_axi_wvalid  <= '0';
            s_axi_bready  <= '0';
        end procedure;

        procedure axi_write (
            addr : in std_logic_vector;
            data : in std_logic_vector
        ) is
            -- normalise ranges (literals come in ascending)
            variable v_addr  : std_logic_vector(addr'length - 1 downto 0) := addr;
            variable v_data  : std_logic_vector(data'length - 1 downto 0) := data;
            variable v_order : integer;
            variable v_gap   : integer;
        begin
            -- ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
            -- ===========================================
            -- AXI4-LITE WRITE TRANSACTION TIMING DIAGRAM
            -- ===========================================
            --               __    __    __    __    __    __    __    __    __
            -- ACLK       __|  |__|  |__|  |__|  |__|  |__|  |__|  |__|  |__|  |__
            -- 
            --             __________ ____________________________________________
            -- AWADDR     <__ADDR0___X__________________ADDR1_____________________>
            --                        __________________
            -- AWVALID    ___________|                  |_________________________
            --                                    ______
            -- AWREADY   ________________________|      |_________________________
            --            ___________ ____________________________________________
            -- WDATA      ___________X______DATA__________________________________>
            --            ___________ ____________________________________________
            -- WSTRB      ___________X______STRB__________________________________>
            --                        __________________
            -- WVALID     ___________|                  |_________________________
            --                                    ______
            -- WREADY     _______________________|      |_________________________
            --            _____________________________ __________________________
            -- BRESP      _____________________________X__OKAY / SLVERR __________>
            --                                          __________________
            -- BVALID     _____________________________|                  |________
            --                                                   _________
            -- BREADY     ______________________________________|         |________
            -- 
            -- ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
            s_axi_wstrb <= "1111";
            -------------------
            -- AWADDR/WDATA
            -------------------
            -- RANDOM ORDER: 0 = AW first, 1 = W first, 2 = same cycle
            v_order := f_rand_int(0, 2);
            v_gap   := f_rand_int(0, 3);
            case v_order is
                when 0 =>
                    s_axi_awaddr  <= v_addr(s_axi_awaddr'range);
                    s_axi_awvalid <= '1';
                    wait_clock(s_axi_aclk, v_gap);
                    s_axi_wdata  <= v_data;
                    s_axi_wvalid <= '1';
                when 1 =>
                    s_axi_wdata  <= v_data;
                    s_axi_wvalid <= '1';
                    wait_clock(s_axi_aclk, v_gap);
                    s_axi_awaddr  <= v_addr(s_axi_awaddr'range);
                    s_axi_awvalid <= '1';
                when others =>
                    s_axi_awaddr  <= v_addr(s_axi_awaddr'range);
                    s_axi_awvalid <= '1';
                    s_axi_wdata   <= v_data;
                    s_axi_wvalid  <= '1';
            end case;

            wait until s_axi_awready = '1' for C_TIMEOUT;
            assert s_axi_awready = '1' report "S_AXI_AWREADY erroneously still held LO" severity failure;
            assert s_axi_wready = '1' report "S_AXI_WREADY erroneously still held LO" severity failure;
            wait_clock(s_axi_aclk);
            s_axi_awvalid <= '0';
            s_axi_wvalid  <= '0';
            ------------
            -- BRESP
            ------------
            -- RANDOM HICCUP
            wait_clock(s_axi_aclk, f_rand_int(0, 3));
            if (s_axi_bvalid = '0') then
                wait until s_axi_bvalid = '1' for C_TIMEOUT;
            end if;
            assert s_axi_bvalid = '1' report "S_AXI_BVALID erroneously still held LO" severity failure;
            assert s_axi_bresp = "00" report "S_AXI_BRESP reported SLVERR" severity failure;
            s_axi_bready <= '1';
            wait_clock(s_axi_aclk);
            s_axi_bready <= '0';
            wait_clock(s_axi_aclk);
            assert s_axi_bvalid = '0' report "S_AXI_BVALID erroneously still held HI" severity failure;
        end procedure;

        procedure axi_read (
            addr : in std_logic_vector
        ) is
            variable v_addr     : std_logic_vector(addr'length - 1 downto 0) := addr;
            variable v_rand_int : integer;
        begin
            -- ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
            -- ===========================================
            -- AXI4-LITE READ TRANSACTION TIMING DIAGRAM
            -- ===========================================
            -- 
            --               __    __    __    __    __    __    __    __    __
            -- ACLK       __|  |__|  |__|  |__|  |__|  |__|  |__|  |__|  |__|  |__
            -- 
            --             ________________________________________________________
            -- ARADDR     <______________________  ADDR  __________________________>
            --                        __________________
            -- ARVALID    ___________|                  |__________________________
            --                                    ______
            -- ARREADY    _______________________|      |__________________________
            --            _____________________________ _________________ _________
            -- RDATA      _____________________________X_____ DATA ______X_________>
            --            _____________________________ _________________ _________
            -- RRESP      _____________________________X__ OKAY/SLVERR __X_________>
            --                                          __________________
            -- RVALID     _____________________________|                  |________
            --                                                   _________
            -- RREADY     ______________________________________|         |________
            -- 
            -- ~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~~
            s_axi_araddr  <= v_addr(s_axi_araddr'range);
            s_axi_arvalid <= '1';
            if (s_axi_arready = '0') then
                wait until s_axi_arready = '1' for C_TIMEOUT;
                wait_clock(s_axi_aclk);
            end if;
            s_axi_arvalid <= '0';
            assert s_axi_arready = '1' report "S_AXI_ARREADY erroneously still held LO" severity failure;
            if (s_axi_rvalid = '0') then
                wait until s_axi_rvalid = '1' for C_TIMEOUT;
            end if;
            -- HICCUP
            v_rand_int := f_rand_int;
            wait_clock(s_axi_aclk, v_rand_int);
            assert s_axi_rvalid = '1' report "S_AXI_RVALID erroneously still held LO" severity failure;
            assert s_axi_rresp = "00" report "S_AXI_RRESP reported SLVERR" severity failure;
            --------------
            -- RREADY
            --------------
            s_axi_rready <= '1';
            wait_clock(s_axi_aclk);
            s_axi_rready <= '0';
            wait_clock(s_axi_aclk);
            assert s_axi_rvalid = '0' report "S_AXI_RVALID erroneously still held HI" severity failure;
        end procedure;

        -- read + compare rdata
        procedure read_check (
            addr     : in std_logic_vector;
            expected : in std_logic_vector;
            msg      : in string
        ) is
        begin
            axi_read(addr);
            check_equal(s_axi_rdata, expected, msg);
        end procedure;

        -- zero-extend to 32b
        function f_ext(v : std_logic_vector) return std_logic_vector is
        begin
            return std_logic_vector(resize(unsigned(v), 32));
        end function;

        function f_ext(b : std_logic) return std_logic_vector is
            variable v_r     : std_logic_vector(31 downto 0) := (others => '0');
        begin
            v_r(0) := b;
            return v_r;
        end function;

        function f_status(busy : std_logic; err_len : std_logic; cfg_pending : std_logic) return std_logic_vector is
            variable v_r : std_logic_vector(31 downto 0) := (others => '0');
        begin
            v_r(C_STATUS_BUSY_POS)        := busy;
            v_r(C_STATUS_ERR_LEN_POS)     := err_len;
            v_r(C_STATUS_CFG_PENDING_POS) := cfg_pending;
            return v_r;
        end function;

        -- write all 7 config regs
        procedure write_cfg (cfg : in t_sobel_config) is
        begin
            axi_write(C_REG_BLUR, f_ext(cfg.blur));
            axi_write(C_REG_KERNEL, f_ext(cfg.kernel));
            axi_write(C_REG_THRESHOLD, f_ext(cfg.threshold));
            axi_write(C_REG_GAIN_SHIFT, f_ext(cfg.gain_shift));
            axi_write(C_REG_OUT_FMT, f_ext(cfg.out_fmt));
            axi_write(C_REG_IMG_HEIGHT, f_ext(cfg.img_height));
            axi_write(C_REG_IMG_WIDTH, f_ext(cfg.img_width));
        end procedure;

        -- read all 7 config regs (staging) and compare
        procedure read_check_cfg (cfg : in t_sobel_config; msg : in string) is
        begin
            read_check(C_REG_BLUR, f_ext(cfg.blur), msg & ": BLUR");
            read_check(C_REG_KERNEL, f_ext(cfg.kernel), msg & ": KERNEL");
            read_check(C_REG_THRESHOLD, f_ext(cfg.threshold), msg & ": THRESHOLD");
            read_check(C_REG_GAIN_SHIFT, f_ext(cfg.gain_shift), msg & ": GAIN_SHIFT");
            read_check(C_REG_OUT_FMT, f_ext(cfg.out_fmt), msg & ": OUT_FMT");
            read_check(C_REG_IMG_HEIGHT, f_ext(cfg.img_height), msg & ": IMG_HEIGHT");
            read_check(C_REG_IMG_WIDTH, f_ext(cfg.img_width), msg & ": IMG_WIDTH");
        end procedure;

        procedure check_pending (cfg : in t_sobel_config; valid : in std_logic; msg : in string) is
        begin
            check(o_pending_cfg = cfg, msg & ": o_pending_cfg mismatch");
            check_equal(o_pending_cfg_valid, valid, msg & ": o_pending_cfg_valid");
        end procedure;

        procedure axi_commit is
        begin
            axi_write(C_REG_COMMIT, x"0000_0001");
        end procedure;

        -- plain 1-clk pulse via p_pulse_drv
        procedure drv_pulse (signal flag : out std_logic) is
        begin
            flag <= '1';
            wait until tb_drv_done = '1' for C_TIMEOUT;
            assert tb_drv_done = '1' report "p_pulse_drv did not finish" severity failure;
            flag <= '0';
            wait until tb_drv_done = '0' for C_TIMEOUT;
            wait_clock(s_axi_aclk, 2);
        end procedure;

        -- arm right before the target write & finish after it
        procedure drv_arm (signal flag : out std_logic; addr : in std_logic_vector(7 downto 0)) is
        begin
            tb_arm_addr <= addr;
            flag        <= '1';
        end procedure;

        procedure drv_arm_finish (signal flag : out std_logic) is
        begin
            wait until tb_drv_done = '1' for C_TIMEOUT;
            assert tb_drv_done = '1' report "p_pulse_drv did not finish" severity failure;
            flag <= '0';
            wait until tb_drv_done = '0' for C_TIMEOUT;
            wait_clock(s_axi_aclk, 2);
        end procedure;

        -- frame_done pulse with given i_cycle_cnt
        procedure frame_done (cnt : in std_logic_vector(31 downto 0)) is
        begin
            i_cycle_cnt  <= cnt;
            i_frame_done <= '1';
            wait_clock(s_axi_aclk);
            i_frame_done <= '0';
            wait_clock(s_axi_aclk, 2);
        end procedure;

        procedure do_reset is
        begin
            s_axi_aresetn <= '0';
            wait_clock(s_axi_aclk, 4);
            s_axi_aresetn <= '1';
            wait_clock(s_axi_aclk, 4);
        end procedure;

        -- all reset values
        procedure check_reset_state (msg : in string) is
        begin
            read_check_cfg(C_DEFAULT_SOBEL_CONFIG, msg);
            read_check(C_REG_COMMIT, x"0000_0000", msg & ": COMMIT");
            read_check(C_REG_SOFT_RESET, x"0000_0000", msg & ": SOFT_RESET");
            read_check(C_REG_STATUS, x"0000_0000", msg & ": STATUS");
            read_check(C_REG_CYCLE_COUNT, x"0000_0000", msg & ": CYCLE_COUNT");
            read_check(C_REG_FRAME_COUNT, x"0000_0000", msg & ": FRAME_COUNT");
            check_pending(C_DEFAULT_SOBEL_CONFIG, '0', msg);
        end procedure;

        -- distinct test patterns
        constant C_CFG_A : t_sobel_config := (
        blur       => '1',
        kernel     => '0',
        threshold  => x"A5C3",
        gain_shift => "1010",
        out_fmt    => '1',
        img_height => x"3C5",
        img_width  => x"7B2"
        );
        constant C_CFG_B : t_sobel_config := (
        blur       => '0',
        kernel     => '1',
        threshold  => x"1E96",
        gain_shift => "0011",
        out_fmt    => '1',
        img_height => x"0F0",
        img_width  => x"5A5"
        );
        constant C_CFG_C : t_sobel_config := (
        blur       => '1',
        kernel     => '1',
        threshold  => x"0777",
        gain_shift => "1111",
        out_fmt    => '0',
        img_height => x"123",
        img_width  => x"456"
        );

        variable v_cnt : integer;
    begin
        test_runner_setup(runner, runner_cfg);
        -- Init + reset
        axi_init;
        i_busy        <= '0';
        i_frame_done  <= '0';
        i_cycle_cnt   <= (others => '0');
        s_axi_aresetn <= '0';
        wait_clock(s_axi_aclk, 4);
        s_axi_aresetn <= '1';
        wait_clock(s_axi_aclk, 4);

        if run("basics") then
            -----------------------------
            -- 1. READ VER_NO
            -----------------------------
            read_check(C_REG_VER_NO, C_VER_NO_VALUE, "VER_NO");
            -----------------------------
            -- 2. READ UNMAPPED SPACE
            --  Should not hang bus!
            -----------------------------
            read_check(x"FF", x"DEAD_C0DE", "Unmapped read 0xFF");
            read_check(x"FC", x"DEAD_C0DE", "Unmapped read 0xFC");
            -----------------------------
            -- 3. UNMAPPED / READ-ONLY WRITES
            --  No hang, bresp OK, nothing changes
            -----------------------------
            axi_write(x"FF", x"FFFF_FFFF");
            axi_write(x"FC", x"FFFF_FFFF");
            axi_write(C_REG_VER_NO, x"FFFF_FFFF");
            axi_write(C_REG_CYCLE_COUNT, x"FFFF_FFFF");
            axi_write(C_REG_FRAME_COUNT, x"FFFF_FFFF");
            read_check(C_REG_VER_NO, C_VER_NO_VALUE, "VER_NO after RO write");
            read_check(C_REG_CYCLE_COUNT, x"0000_0000", "CYCLE_COUNT after RO write");
            read_check(C_REG_FRAME_COUNT, x"0000_0000", "FRAME_COUNT after RO write");
            read_check(x"FF", x"DEAD_C0DE", "Unmapped read after write");
            read_check(C_REG_THRESHOLD, f_ext(C_DEFAULT_SOBEL_CONFIG.threshold), "THRESHOLD after unmapped write");
            -----------------------------
            -- 4. BACK-TO-BACK TRANSACTIONS
            -- No lockups!
            -----------------------------
            for i in 0 to 3 loop
                axi_read(C_REG_VER_NO);
                axi_read(C_REG_BLUR);
                axi_read(C_REG_KERNEL);
                axi_read(C_REG_THRESHOLD);
                axi_write(C_REG_BLUR, x"0000_0000");
                axi_write(C_REG_KERNEL, x"0000_0000");
                axi_write(C_REG_THRESHOLD, x"0000_0000");
                axi_write(C_REG_GAIN_SHIFT, x"0000_0000");
            end loop;

        elsif run("reset_defaults") then
            check_reset_state("after reset");
            -- dirty everything
            write_cfg(C_CFG_A);
            axi_commit;
            drv_pulse(tb_pulse_err);
            frame_done(x"CAFE_F00D");
            i_busy <= '1';
            read_check(C_REG_STATUS, f_status('1', '1', '1'), "dirty STATUS");
            read_check(C_REG_FRAME_COUNT, x"0000_0001", "dirty FRAME_COUNT");
            -- reset again
            i_busy <= '0';
            do_reset;
            check_reset_state("after 2nd reset");

        elsif run("regs_readback") then
            -- all-ones write: only field width reads back
            axi_write(C_REG_BLUR, x"FFFF_FFFF");
            read_check(C_REG_BLUR, x"0000_0001", "BLUR width");
            axi_write(C_REG_KERNEL, x"FFFF_FFFF");
            read_check(C_REG_KERNEL, x"0000_0001", "KERNEL width");
            axi_write(C_REG_THRESHOLD, x"FFFF_FFFF");
            read_check(C_REG_THRESHOLD, x"0000_FFFF", "THRESHOLD width");
            axi_write(C_REG_GAIN_SHIFT, x"FFFF_FFFF");
            read_check(C_REG_GAIN_SHIFT, x"0000_000F", "GAIN_SHIFT width");
            axi_write(C_REG_OUT_FMT, x"FFFF_FFFF");
            read_check(C_REG_OUT_FMT, x"0000_0001", "OUT_FMT width");
            axi_write(C_REG_IMG_HEIGHT, x"FFFF_FFFF");
            read_check(C_REG_IMG_HEIGHT, x"0000_0FFF", "IMG_HEIGHT width");
            axi_write(C_REG_IMG_WIDTH, x"FFFF_FFFF");
            read_check(C_REG_IMG_WIDTH, x"0000_0FFF", "IMG_WIDTH width");
            -- write all first, read all after (address decode aliasing)
            write_cfg(C_CFG_A);
            read_check_cfg(C_CFG_A, "pattern A");
            write_cfg(C_CFG_B);
            read_check_cfg(C_CFG_B, "pattern B");
            write_cfg(C_CFG_C);
            read_check_cfg(C_CFG_C, "pattern C");

        elsif run("commit") then
            -- staging only: pending untouched
            write_cfg(C_CFG_A);
            check_pending(C_DEFAULT_SOBEL_CONFIG, '0', "staged A");
            -- commit 0: no effect
            axi_write(C_REG_COMMIT, x"0000_0000");
            check_pending(C_DEFAULT_SOBEL_CONFIG, '0', "commit 0");
            read_check(C_REG_STATUS, f_status('0', '0', '0'), "STATUS after commit 0");
            -- commit 1
            axi_commit;
            check_pending(C_CFG_A, '1', "commit A");
            read_check(C_REG_STATUS, f_status('0', '0', '1'), "STATUS after commit A");
            -- stage B: pending keeps A
            write_cfg(C_CFG_B);
            check_pending(C_CFG_A, '1', "staged B");
            -- commit again before ready: last wins
            axi_commit;
            check_pending(C_CFG_B, '1', "commit B (last wins)");
            -- ready pulse: valid drops, value stays
            drv_pulse(tb_pulse_ready);
            check_pending(C_CFG_B, '0', "after ready");
            read_check(C_REG_STATUS, f_status('0', '0', '0'), "STATUS after ready");
            -- staging change does not touch pending
            write_cfg(C_CFG_C);
            check_pending(C_CFG_B, '0', "staged C after ready");
            read_check_cfg(C_CFG_C, "staging after ready");

        elsif run("commit_same_cycle_as_ready") then
            write_cfg(C_CFG_A);
            axi_commit;
            check_pending(C_CFG_A, '1', "commit A");
            write_cfg(C_CFG_B);
            -- ready pulse aligned to landing edge of COMMIT write -> commit wins
            drv_arm(tb_arm_ready, C_REG_COMMIT(7 downto 0));
            axi_commit;
            drv_arm_finish(tb_arm_ready);
            check_pending(C_CFG_B, '1', "commit B same cycle as ready");
            read_check(C_REG_STATUS, f_status('0', '0', '1'), "STATUS cfg_pending");

        elsif run("soft_reset") then
            -- committed + pending state first
            write_cfg(C_CFG_A);
            axi_commit;
            write_cfg(C_CFG_B);
            check_pending(C_CFG_A, '1', "setup");
            -- write 0: no pulse
            v_cnt := tb_soft_reset_cnt;
            axi_write(C_REG_SOFT_RESET, x"0000_0000");
            wait_clock(s_axi_aclk, 4);
            check_equal(tb_soft_reset_cnt - v_cnt, 0, "soft_reset pulse cycles for write 0");
            -- write 1: exactly 1 cycle
            v_cnt := tb_soft_reset_cnt;
            axi_write(C_REG_SOFT_RESET, x"0000_0001");
            wait_clock(s_axi_aclk, 4);
            check_equal(tb_soft_reset_cnt - v_cnt, 1, "soft_reset pulse cycles for write 1");
            check_equal(o_soft_reset, '0', "o_soft_reset idle");
            -- config untouched
            check_pending(C_CFG_A, '1', "pending after soft reset");
            read_check_cfg(C_CFG_B, "staging after soft reset");
            read_check(C_REG_SOFT_RESET, x"0000_0000", "SOFT_RESET reads 0");

        elsif run("status") then
            -- busy passthrough
            i_busy <= '1';
            wait_clock(s_axi_aclk, 2);
            read_check(C_REG_STATUS, f_status('1', '0', '0'), "busy=1");
            i_busy <= '0';
            wait_clock(s_axi_aclk, 2);
            read_check(C_REG_STATUS, f_status('0', '0', '0'), "busy=0");
            -- err_len: sticky, W1C
            drv_pulse(tb_pulse_err);
            read_check(C_REG_STATUS, f_status('0', '1', '0'), "err_len set");
            wait_clock(s_axi_aclk, 4);
            read_check(C_REG_STATUS, f_status('0', '1', '0'), "err_len sticky");
            axi_write(C_REG_STATUS, x"0000_0000");
            read_check(C_REG_STATUS, f_status('0', '1', '0'), "write 0 no effect");
            axi_write(C_REG_STATUS, x"FFFF_FFFD"); -- all but bit1
            read_check(C_REG_STATUS, f_status('0', '1', '0'), "other bits no effect");
            axi_write(C_REG_STATUS, x"0000_0002");
            read_check(C_REG_STATUS, f_status('0', '0', '0'), "write 1 clears");
            -- set beats clear in same cycle
            drv_pulse(tb_pulse_err);
            read_check(C_REG_STATUS, f_status('0', '1', '0'), "err_len set again");
            drv_arm(tb_arm_err, C_REG_STATUS(7 downto 0));
            axi_write(C_REG_STATUS, x"0000_0002");
            drv_arm_finish(tb_arm_err);
            read_check(C_REG_STATUS, f_status('0', '1', '0'), "set beats clear");

        elsif run("counters") then
            frame_done(x"0000_0011");
            read_check(C_REG_CYCLE_COUNT, x"0000_0011", "CYCLE_COUNT 1st");
            read_check(C_REG_FRAME_COUNT, x"0000_0001", "FRAME_COUNT 1st");
            frame_done(x"DEAD_BEEF");
            frame_done(x"0001_E240");
            read_check(C_REG_CYCLE_COUNT, x"0001_E240", "CYCLE_COUNT last");
            read_check(C_REG_FRAME_COUNT, x"0000_0003", "FRAME_COUNT N");
            -- i_cycle_cnt change without frame_done: hold
            i_cycle_cnt <= x"1234_5678";
            wait_clock(s_axi_aclk, 4);
            read_check(C_REG_CYCLE_COUNT, x"0001_E240", "CYCLE_COUNT holds");
            read_check(C_REG_FRAME_COUNT, x"0000_0003", "FRAME_COUNT holds");

        end if;
        test_runner_cleanup(runner);
    end process main;
    -- ==========================================================================
end;
