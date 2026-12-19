----------------------------------------------------------------------
-- Author:      Ludvig Snihs
-- Date:        
-- Description: Registers for the Sobel edge detection core. 
--              Used by the AXI4 Lite interface.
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
        o_pending_cfg       : out t_config;
        o_pending_cfg_valid : out std_logic;
        i_pending_cfg_ready : in std_logic;
        --------------------------
        -- Misc ctrl/status
        --------------------------
        o_soft_reset : out std_logic;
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
    -- Types
    -------------
    -------------
    -- Signals
    -------------
    signal r_pending_cfg : t_sobel_config := C_EMPTY_SOBEL_CONFIG;

    signal r_arready        : std_logic                                        := '0';
    signal r_rvalid         : std_logic                                        := '0';
    signal r_awready_wready : std_logic                                        := '0';
    signal r_bvalid         : std_logic                                        := '0';
    signal r_commit         : std_logic                                        := '0';
    signal r_blur_en        : std_logic                                        := '0';
    signal r_kernel_sel     : std_logic                                        := '0';
    signal r_threshold      : std_logic_vector(r_pending_cfg.threshold'range)  := (others => '0');
    signal r_gain_shift     : std_logic_vector(r_pending_cfg.gain_shift'range) := (others => '0');
    signal r_out_fmt        : std_logic                                        := '0';
    signal r_img_height     : std_logic_vector(r_pending_cfg.img_height'range) := (others => '0');
    signal r_img_width      : std_logic_vector(r_pending_cfg.img_width'range)  := (others => '0');
    signal r_soft_reset     : std_logic                                        := '0';

    -------------
    -- Attributes
    -------------
    -- -------------
    -- Functions
    -- -------------

begin
    -- ==========================================================================
    -- Combinatorial
    -- Axi connections
    s_axi_rvalid  <= r_rvalid;
    s_axi_arready <= r_arready;
    s_axi_awready <= r_awready_wready;
    s_axi_wready  <= r_awready_wready;
    s_axi_bvalid  <= r_bvalid;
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
                r_rvalid <= '1';
                case s_axi_araddr is
                    when C_REG_VER_NO(s_axi_araddr'range) =>
                        -- VER NO
                        s_axi_rdata <= C_VER_NO_VALUE;
                    when C_REG_BLUR(s_axi_araddr'range) =>
                        -- BLUR
                        s_axi_rdata    <= (others => '0');
                        s_axi_rdata(0) <= r_blur_en;
                    when C_REG_KERNEL(s_axi_araddr'range) =>
                        -- KERNEL 
                        s_axi_rdata    <= (others => '0');
                        s_axi_rdata(0) <= r_kernel_sel;
                    when C_REG_THRESHOLD(s_axi_araddr'range) =>
                        -- THRESHOLD
                        s_axi_rdata                    <= (others => '0');
                        s_axi_rdata(r_threshold'range) <= r_threshold;
                    when C_REG_GAIN_SHIFT(s_axi_araddr'range) =>
                        -- GAIN SHIFT
                        s_axi_rdata                     <= (others => '0');
                        s_axi_rdata(r_gain_shift'range) <= r_gain_shift;
                    when C_REG_OUT_FMT(s_axi_araddr'range) =>
                        -- OUTPUT FORMAT
                        s_axi_rdata    <= (others => '0');
                        s_axi_rdata(0) <= r_out_fmt;
                    when C_REG_IMG_HEIGHT(s_axi_araddr'range) =>
                        -- IMAGE HEIGHT
                        s_axi_rdata                     <= (others => '0');
                        s_axi_rdata(r_img_height'range) <= r_img_height;
                    when C_REG_IMG_WIDTH(s_axi_araddr'range) =>
                        -- IMAGE WIDTH
                        s_axi_rdata                    <= (others => '0');
                        s_axi_rdata(r_img_width'range) <= r_img_width;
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
            r_awready_wready <= '0';
            r_bvalid         <= '0';
            s_axi_bresp      <= (others => '0');
        elsif rising_edge(s_axi_aclk) then
            -- Defaults
            r_commit     <= '0';
            r_soft_reset <= '0';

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
                        r_blur_en <= s_axi_wdata(0);
                    when C_REG_KERNEL(s_axi_awaddr'range) =>
                        -- KERNEL
                        r_kernel_sel <= s_axi_wdata(0);
                    when C_REG_THRESHOLD(s_axi_awaddr'range) =>
                        -- THERSHOLD
                        r_threshold <= s_axi_wdata(r_threshold'range);
                    when C_REG_GAIN_SHIFT(s_axi_awaddr'range) =>
                        -- GAIN SHIFT
                        r_gain_shift <= s_axi_wdata(r_gain_shift'range);
                    when C_REG_OUT_FMT(s_axi_awaddr'range) =>
                        -- OUTPUT FORMAT
                        r_out_fmt <= s_axi_wdata(0);
                    when C_REG_COMMIT(s_axi_awaddr'range) =>
                        -- COMMIT
                        r_commit <= '1';
                    when C_REG_IMG_HEIGHT(s_axi_awaddr'range) =>
                        -- IMG HEIGHT
                        r_img_height <= s_axi_wdata(r_img_height'range);
                    when C_REG_IMG_WIDTH(s_axi_awaddr'range) =>
                        -- IMG WIDTH
                        r_img_width <= s_axi_wdata(r_img_width'range);
                    when C_REG_SOFT_RESET(s_axi_awaddr'range) =>
                        -- SOFT RESET
                        r_soft_reset <= '1';
                    when others =>
                        null;
                end case;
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
    -- TODO pending config
    -- ==========================================================================
end architecture;