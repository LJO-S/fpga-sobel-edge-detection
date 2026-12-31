library ieee;
use ieee.std_logic_1164.all;
-- 
use work.sobel_config_pkg.all;
-- 
entity sobel_top is
    port (
        aclk    : in std_logic;
        aresetn : in std_logic; -- from PS peripheral_aresetn
        --------------------------
        -- AXI4-Lite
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
        -- AXI4-Stream
        --------------------------
        -- In
        s_axis_tdata  : in std_logic_vector(7 downto 0);
        s_axis_tvalid : in std_logic;
        s_axis_tlast  : in std_logic;
        s_axis_tready : out std_logic;
        -- Out
        m_axis_tdata  : out std_logic_vector(7 downto 0);
        m_axis_tvalid : out std_logic;
        m_axis_tlast  : out std_logic;
        m_axis_tready : in std_logic
    );
end entity sobel_top;

architecture rtl of sobel_top is
    signal w_soft_reset        : std_logic;
    signal w_core_reset        : std_logic;
    signal w_pending_cfg       : t_sobel_config;
    signal w_pending_cfg_ready : std_logic;
    signal w_status_busy       : std_logic;
    signal w_status_err_len    : std_logic;
    signal w_status_frame_done : std_logic;
    signal w_status_cycle_cnt  : std_logic_vector(31 downto 0);
begin
    -- =============================================================================
    p_reset : process (w_soft_reset, aresetn)
    begin
        w_core_reset <= w_soft_reset or not(aresetn);
    end process p_reset;
    -- =============================================================================
    sobel_core_inst : entity work.sobel_core
        port map
        (
            clk   => aclk,
            reset => w_core_reset,
            -- Config
            i_pending_cfg       => w_pending_cfg,
            o_pending_cfg_ready => w_pending_cfg_ready,
            -- AXI4-Stream
            -- in
            s_axis_tdata  => s_axis_tdata,
            s_axis_tvalid => s_axis_tvalid,
            s_axis_tlast  => s_axis_tlast,
            s_axis_tready => s_axis_tready,
            -- out
            m_axis_tdata  => m_axis_tdata,
            m_axis_tvalid => m_axis_tvalid,
            m_axis_tlast  => m_axis_tlast,
            m_axis_tready => m_axis_tready,
            -- Status
            o_busy       => w_status_busy,
            o_err_len    => w_status_err_len,
            o_frame_done => w_status_frame_done,
            o_cycle_cnt  => w_status_cycle_cnt
        );
    -- =============================================================================
    sobel_regs_inst : entity work.sobel_regs
        port map
        (
            -- AXI4-Lite
            s_axi_aclk    => aclk,
            s_axi_aresetn => aresetn,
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
            -- Config
            o_pending_cfg       => w_pending_cfg,
            o_pending_cfg_valid => open, -- core doesnt need this
            i_pending_cfg_ready => w_pending_cfg_ready,
            -- Status
            o_soft_reset => w_soft_reset,
            i_busy       => w_status_busy,
            i_err_len    => w_status_err_len,
            i_frame_done => w_status_frame_done,
            i_cycle_cnt  => w_status_cycle_cnt
        );
    -- =============================================================================
end architecture;