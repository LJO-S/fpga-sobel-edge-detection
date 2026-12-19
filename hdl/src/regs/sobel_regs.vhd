----------------------------------------------------------------------
-- Author:      Ludvig Snihs
-- Date:
-- Description: Registers for the Sobel edge detection core.
--              Used by the AXI4 Lite interface.
--
--              Config path: AXI writes -> staging -> (write 1 to COMMIT) -> pending.
--              Core latches pending -> active at frame start and pulses
--              i_pending_cfg_ready. valid = committed but not yet taken
--              (STATUS.cfg_pending). Commit wins over ready in same cycle.
--              Reads return staging. COMMIT and SOFT_RESET read 0.
----------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
--
use work.sobel_regs_pkg.all;
use work.sobel_config_pkg.all;
--
entity sobel_regs is
    port (
        s_axi_aclk    : in std_logic;
        s_axi_aresetn : in std_logic; -- MUST COME FROM SYS_CPU_RESETN!!!
        --------------------------
        -- AXI4 Lite interface
        --------------------------
        -- RADDR
        s_axi_araddr  : in std_logic_vector(7 downto 0);
        s_axi_arprot  : in std_logic_vector(2 downto 0); -- IGNORED
        s_axi_arvalid : in std_logic;
        s_axi_arready : out std_logic;
        -- RDATA
        s_axi_rdata  : out std_logic_vector(31 downto 0);
        s_axi_rvalid : out std_logic;
        s_axi_rresp  : out std_logic_vector(1 downto 0);
        s_axi_rready : in std_logic;
        -- WADDR
        s_axi_awaddr  : in std_logic_vector(7 downto 0);
        s_axi_awprot  : in std_logic_vector(2 downto 0); -- IGNORED
        s_axi_awvalid : in std_logic;
        s_axi_awready : out std_logic;
        -- WDATA
        s_axi_wdata  : in std_logic_vector(31 downto 0);
        s_axi_wstrb  : in std_logic_vector(3 downto 0); -- IGNORED
        s_axi_wvalid : in std_logic;
        s_axi_wready : out std_logic;
        -- WRESP
        s_axi_bresp  : out std_logic_vector(1 downto 0);
        s_axi_bvalid : out std_logic;
        s_axi_bready : in std_logic;
        --------------------------
        -- Output config
        --------------------------
        o_pending_cfg       : out t_sobel_config;
        o_pending_cfg_valid : out std_logic;
        i_pending_cfg_ready : in std_logic;
        --------------------------
        -- Misc ctrl/status
        --------------------------
        o_soft_reset : out std_logic; -- resets core
        i_busy       : in std_logic;
        i_err_len    : in std_logic;
        i_frame_done : in std_logic;
        i_cycle_cnt  : in std_logic_vector(31 downto 0)
    );
end entity sobel_regs;

architecture rtl of sobel_regs is
    -------------
    -- Constants
    -------------
    -------------
    -- Signals
    -------------
    signal r_arready        : std_logic := '0';
    signal r_rvalid         : std_logic := '0';
    signal r_awready_wready : std_logic := '0';
    signal r_bvalid         : std_logic := '0';

    signal r_staging_cfg       : t_sobel_config := C_DEFAULT_SOBEL_CONFIG;
    signal r_pending_cfg       : t_sobel_config := C_DEFAULT_SOBEL_CONFIG;
    signal r_pending_cfg_valid : std_logic      := '0';

    signal r_soft_reset : std_logic                     := '0';
    signal r_err_len    : std_logic                     := '0';
    signal r_cycle_cnt  : std_logic_vector(31 downto 0) := (others => '0');
    signal r_frame_cnt  : unsigned(31 downto 0)         := (others => '0');

begin
    -- ==========================================================================
    -- Combinatorial
    -- Axi connections
    s_axi_rvalid  <= r_rvalid;
    s_axi_arready <= r_arready;
    s_axi_awready <= r_awready_wready;
    s_axi_wready  <= r_awready_wready;
    s_axi_bvalid  <= r_bvalid;
    -- Config / ctrl
    o_pending_cfg       <= r_pending_cfg;
    o_pending_cfg_valid <= r_pending_cfg_valid;
    o_soft_reset        <= r_soft_reset;
    -- ==========================================================================
    p_axi_read : process (s_axi_aclk, s_axi_aresetn)
    begin
        if (s_axi_aresetn = '0') then
            r_arready   <= '0';
            r_rvalid    <= '0';
            s_axi_rdata <= (others => '0');
            s_axi_rresp <= (others => '0');
        elsif rising_edge(s_axi_aclk) then
            ------------------
            -- RADDR / RDATA
            ------------------
            if (s_axi_rready = '1') and (r_rvalid = '1') then
                r_rvalid <= '0';
            end if;

            -- Note: gating on rvalid forces master to consume data before new addr
            r_arready <= s_axi_arvalid and not(r_arready) and not(r_rvalid);
            if (r_arready = '1') then
                r_rvalid    <= '1';
                s_axi_rdata <= (others => '0');
                case s_axi_araddr is
                    when C_REG_VER_NO(s_axi_araddr'range) =>
                        -- VER NO
                        s_axi_rdata <= C_VER_NO_VALUE;
                    when C_REG_BLUR(s_axi_araddr'range) =>
                        -- BLUR
                        s_axi_rdata(0) <= r_staging_cfg.blur;
                    when C_REG_KERNEL(s_axi_araddr'range) =>
                        -- KERNEL
                        s_axi_rdata(0) <= r_staging_cfg.kernel;
                    when C_REG_THRESHOLD(s_axi_araddr'range) =>
                        -- THRESHOLD
                        s_axi_rdata(r_staging_cfg.threshold'range) <= r_staging_cfg.threshold;
                    when C_REG_GAIN_SHIFT(s_axi_araddr'range) =>
                        -- GAIN SHIFT
                        s_axi_rdata(r_staging_cfg.gain_shift'range) <= r_staging_cfg.gain_shift;
                    when C_REG_OUT_FMT(s_axi_araddr'range) =>
                        -- OUTPUT FORMAT
                        s_axi_rdata(0) <= r_staging_cfg.out_fmt;
                    when C_REG_IMG_HEIGHT(s_axi_araddr'range) =>
                        -- IMAGE HEIGHT
                        s_axi_rdata(r_staging_cfg.img_height'range) <= r_staging_cfg.img_height;
                    when C_REG_IMG_WIDTH(s_axi_araddr'range) =>
                        -- IMAGE WIDTH
                        s_axi_rdata(r_staging_cfg.img_width'range) <= r_staging_cfg.img_width;
                    when C_REG_COMMIT(s_axi_araddr'range) =>
                        null;
                    when C_REG_SOFT_RESET(s_axi_araddr'range) =>
                        null;
                    when C_REG_STATUS(s_axi_araddr'range) =>
                        -- STATUS
                        s_axi_rdata(C_STATUS_BUSY_POS)        <= i_busy;
                        s_axi_rdata(C_STATUS_ERR_LEN_POS)     <= r_err_len;
                        s_axi_rdata(C_STATUS_CFG_PENDING_POS) <= r_pending_cfg_valid;
                    when C_REG_CYCLE_COUNT(s_axi_araddr'range) =>
                        -- CYCLES 
                        s_axi_rdata <= r_cycle_cnt;
                    when C_REG_FRAME_COUNT(s_axi_araddr'range) =>
                        -- FRAME COUNT
                        s_axi_rdata <= std_logic_vector(r_frame_cnt);
                    when others =>
                        s_axi_rdata <= x"DEADC0DE";
                end case;
            end if;

            -----------
            -- RRESP
            -----------
            s_axi_rresp <= (others => '0'); -- always OK (00)

        end if;
    end process p_axi_read;
    -- ==========================================================================
    p_axi_write : process (s_axi_aclk, s_axi_aresetn)
    begin
        if (s_axi_aresetn = '0') then
            r_awready_wready    <= '0';
            r_bvalid            <= '0';
            s_axi_bresp         <= (others => '0');
            r_staging_cfg       <= C_DEFAULT_SOBEL_CONFIG;
            r_pending_cfg       <= C_DEFAULT_SOBEL_CONFIG;
            r_pending_cfg_valid <= '0';
            r_soft_reset        <= '0';
            r_err_len           <= '0';
        elsif rising_edge(s_axi_aclk) then
            -- Defaults
            r_soft_reset <= '0';

            -- Core reads pending config
            if (i_pending_cfg_ready = '1') and (r_pending_cfg_valid = '1') then
                r_pending_cfg_valid <= '0';
            end if;

            ------------------
            -- WADDR / WDATA
            ------------------
            if (s_axi_bready = '1') and (r_bvalid = '1') then
                r_bvalid <= '0';
            end if;

            -- Note: gating on bvalid forces master to consume bresp before writing more data
            r_awready_wready <= s_axi_awvalid and s_axi_wvalid and not(r_awready_wready) and not(r_bvalid);
            if (r_awready_wready = '1') then
                r_bvalid <= '1';
                case s_axi_awaddr is
                    when C_REG_BLUR(s_axi_awaddr'range) =>
                        -- BLUR
                        r_staging_cfg.blur <= s_axi_wdata(0);
                    when C_REG_KERNEL(s_axi_awaddr'range) =>
                        -- KERNEL
                        r_staging_cfg.kernel <= s_axi_wdata(0);
                    when C_REG_THRESHOLD(s_axi_awaddr'range) =>
                        -- THRESHOLD
                        r_staging_cfg.threshold <= s_axi_wdata(r_staging_cfg.threshold'range);
                    when C_REG_GAIN_SHIFT(s_axi_awaddr'range) =>
                        -- GAIN SHIFT
                        r_staging_cfg.gain_shift <= s_axi_wdata(r_staging_cfg.gain_shift'range);
                    when C_REG_OUT_FMT(s_axi_awaddr'range) =>
                        -- OUTPUT FORMAT
                        r_staging_cfg.out_fmt <= s_axi_wdata(0);
                    when C_REG_IMG_HEIGHT(s_axi_awaddr'range) =>
                        -- IMG HEIGHT
                        r_staging_cfg.img_height <= s_axi_wdata(r_staging_cfg.img_height'range);
                    when C_REG_IMG_WIDTH(s_axi_awaddr'range) =>
                        -- IMG WIDTH
                        r_staging_cfg.img_width <= s_axi_wdata(r_staging_cfg.img_width'range);
                    when C_REG_COMMIT(s_axi_awaddr'range) =>
                        -- COMMIT
                        if (s_axi_wdata(C_COMMIT_POS) = '1') then
                            r_pending_cfg       <= r_staging_cfg;
                            r_pending_cfg_valid <= '1';
                        end if;
                    when C_REG_SOFT_RESET(s_axi_awaddr'range) =>
                        -- SOFT RESET
                        if (s_axi_wdata(C_SOFT_RESET_POS) = '1') then
                            r_soft_reset <= '1';
                        end if;
                    when C_REG_STATUS(s_axi_awaddr'range) =>
                        -- STATUS: write 1 clears err_len
                        if (s_axi_wdata(C_STATUS_ERR_LEN_POS) = '1') then
                            r_err_len <= '0';
                        end if;
                    when others =>
                        null;
                end case;
            end if;

            -- Error indicator
            if (i_err_len = '1') then
                r_err_len <= '1';
            end if;

            ---------------
            -- BRESP
            ---------------
            s_axi_bresp <= (others => '0');

        end if;
    end process p_axi_write;

    -- ==========================================================================
    -- misc registers
    -- ==========================================================================
    p_status : process (s_axi_aclk, s_axi_aresetn)
    begin
        if (s_axi_aresetn = '0') then
            r_cycle_cnt <= (others => '0');
            r_frame_cnt <= (others => '0');
        elsif rising_edge(s_axi_aclk) then
            if (i_frame_done = '1') then
                r_cycle_cnt <= i_cycle_cnt; -- hold last frame count
                r_frame_cnt <= r_frame_cnt + 1;
            end if;
        end if;
    end process p_status;
    -- ==========================================================================
end architecture;
