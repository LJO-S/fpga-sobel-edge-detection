----------------------------------------------------------------------
-- Author:      Ludvig Snihs
-- Date:        
-- Description: Top level entity for the Sobel edge detection core.
--              Communicates with PS over AXI4 Lite and AXI4 Stream 
--              interfaces.
----------------------------------------------------------------------

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity sobel_top is
    port (
        aclk    : in std_logic;
        aresetn : in std_logic; -- MUST COME FROM SYS_CPU_RESETN!!!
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
        -- AXI4 Stream interface
        --------------------------
        -- Master interface (output)
        m_axis_tdata  : out std_logic_vector(7 downto 0);
        m_axis_tvalid : out std_logic;
        m_axis_tready : in std_logic;
        m_axis_tlast  : out std_logic;
        -- Slave interface (input)
        s_axis_tdata  : in std_logic_vector(7 downto 0);
        s_axis_tvalid : in std_logic;
        s_axis_tready : out std_logic;
        s_axis_tlast  : in std_logic
    );
end entity sobel_top;

architecture rtl of sobel_top is

begin
    -- =============================================================================
    process (aclk)
    begin
        if rising_edge(aclk) then
            null;
        end if;
    end process;
    -- =============================================================================
    sobel_regs_inst : entity work.sobel_regs
        port map
        (
            -- AXI4-Lite
            s_axi_aclk    => s_axi_aclk,
            s_axi_aresetn => s_axi_aresetn,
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
            -- Configuration
            o_pending_cfg       => o_pending_cfg,
            o_pending_cfg_valid => o_pending_cfg_valid,
            i_pending_cfg_ready => i_pending_cfg_ready,
            -- Status/Ctrl
            o_soft_reset => o_soft_reset,
            i_busy       => i_busy,
            i_err_len    => i_err_len,
            i_frame_done => i_frame_done,
            i_cycle_cnt  => i_cycle_cnt
        );
    -- =============================================================================
end architecture;