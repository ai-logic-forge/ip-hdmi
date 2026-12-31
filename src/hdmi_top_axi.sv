//-----------------------------------------------------------------
// HDMI transmitter with APB registers and an AXI4 master for the
// framebuffer and audio DMA. The master only reads.
//
// The registers, AXI port and interrupt are all on the pixel clock,
// clk_i (74.25 MHz for 720p). See docs/integration.md.
//-----------------------------------------------------------------
module hdmi_top_axi
    import sbm_pkg::*;
//-----------------------------------------------------------------
// Params
//-----------------------------------------------------------------
#(
     parameter int AXI_ID_W = 4    // 1 to 16. ID 0 is video, ID 1 is audio
)
//-----------------------------------------------------------------
// Ports
//-----------------------------------------------------------------
(
     input            clk_i             // Pixel clock
    ,input            clk_x5_i          // 5 x clk_i, serialiser bit clock
    ,input            clk_x2p5_i        // 2.5 x clk_i, all three from one PLL
    ,input            rst_i             // Synchronous to clk_i, active high
    ,input            rst_x2p5_i        // Synchronous to clk_x2p5_i, active high

    // TMDS, single ended. Data lanes: 0 blue, 1 green, 2 red
    ,output [2:0]     tmds_data_o
    ,output           tmds_clock_o

    // Registers
    ,input  [7:0]     apb_paddr_i
    ,input            apb_psel_i
    ,input            apb_penable_i
    ,input            apb_pwrite_i
    ,input  [31:0]    apb_pwdata_i
    ,output           apb_pready_o
    ,output [31:0]    apb_prdata_o
    ,output           apb_pslverr_o
    ,output           irq_o

    // AXI4 write address
    ,output            outport_awvalid_o
    ,input             outport_awready_i
    ,output [AXI_ID_W-1:0] outport_awid_o
    ,output [31:0]     outport_awaddr_o
    ,output [7:0]      outport_awlen_o
    ,output [2:0]      outport_awsize_o
    ,output [1:0]      outport_awburst_o
    ,output            outport_awlock_o
    ,output [3:0]      outport_awcache_o
    ,output [2:0]      outport_awprot_o
    ,output [3:0]      outport_awqos_o

    // AXI4 write data
    ,output            outport_wvalid_o
    ,input             outport_wready_i
    ,output [63:0]     outport_wdata_o
    ,output [7:0]      outport_wstrb_o
    ,output            outport_wlast_o

    // AXI4 write response
    ,input             outport_bvalid_i
    ,output            outport_bready_o
    ,input  [AXI_ID_W-1:0] outport_bid_i
    ,input  [1:0]      outport_bresp_i

    // AXI4 read address
    ,output            outport_arvalid_o
    ,input             outport_arready_i
    ,output [AXI_ID_W-1:0] outport_arid_o
    ,output [31:0]     outport_araddr_o
    ,output [7:0]      outport_arlen_o
    ,output [2:0]      outport_arsize_o
    ,output [1:0]      outport_arburst_o
    ,output            outport_arlock_o
    ,output [3:0]      outport_arcache_o
    ,output [2:0]      outport_arprot_o
    ,output [3:0]      outport_arqos_o

    // AXI4 read data
    ,input             outport_rvalid_i
    ,output            outport_rready_o
    ,input  [AXI_ID_W-1:0] outport_rid_i
    ,input  [63:0]     outport_rdata_i
    ,input  [1:0]      outport_rresp_i
    ,input             outport_rlast_i
);

//-----------------------------------------------------------------
// Controller
//-----------------------------------------------------------------
wire       dma_cvalid_w;
wire       dma_cready_w;
sbm_cmd_t  dma_cmd_w;
wire       dma_rvalid_w;
wire       dma_rready_w;
sbm_rsp_t  dma_rsp_w;

hdmi_top
#(
     .VIDEO_ID(16'd0)
    ,.AUDIO_ID(16'd1)
)
u_hdmi
(
     .clk_i(clk_i)
    ,.clk_x5_i(clk_x5_i)
    ,.clk_x2p5_i(clk_x2p5_i)
    ,.rst_i(rst_i)
    ,.rst_x2p5_i(rst_x2p5_i)
    ,.tmds_data_o(tmds_data_o)
    ,.tmds_clock_o(tmds_clock_o)
    ,.psel_i(apb_psel_i)
    ,.penable_i(apb_penable_i)
    ,.pwrite_i(apb_pwrite_i)
    ,.paddr_i(apb_paddr_i)
    ,.pwdata_i(apb_pwdata_i)
    ,.prdata_o(apb_prdata_o)
    ,.pready_o(apb_pready_o)
    ,.pslverr_o(apb_pslverr_o)
    ,.irq_o(irq_o)
    ,.outport_cvalid_o(dma_cvalid_w)
    ,.outport_cready_i(dma_cready_w)
    ,.outport_cwrite_o(dma_cmd_w.write)
    ,.outport_caddr_o(dma_cmd_w.addr)
    ,.outport_ctype_o(dma_cmd_w.btype)
    ,.outport_cid_o(dma_cmd_w.id)
    ,.outport_clen_o(dma_cmd_w.len)
    ,.outport_csize_o(dma_cmd_w.size)
    ,.outport_cfirst_o(dma_cmd_w.first)
    ,.outport_clast_o(dma_cmd_w.last)
    ,.outport_cdata_o(dma_cmd_w.data)
    ,.outport_cstrb_o(dma_cmd_w.strb)
    ,.outport_rvalid_i(dma_rvalid_w)
    ,.outport_rid_i(dma_rsp_w.id)
    ,.outport_rdata_i(dma_rsp_w.data)
    ,.outport_rready_o(dma_rready_w)
);

//-----------------------------------------------------------------
// DMA to AXI4
//-----------------------------------------------------------------
sbm_axi4
#(
    .ID_W(AXI_ID_W)
)
u_axi
(
     .clk_i(clk_i)
    ,.rst_i(rst_i)
    ,.inport_cvalid_i(dma_cvalid_w)
    ,.inport_cready_o(dma_cready_w)
    ,.inport_cmd_i(dma_cmd_w)
    ,.inport_rvalid_o(dma_rvalid_w)
    ,.inport_rready_i(dma_rready_w)
    ,.inport_rsp_o(dma_rsp_w)
    ,.outport_awvalid_o (outport_awvalid_o)
    ,.outport_awready_i (outport_awready_i)
    ,.outport_awid_o    (outport_awid_o)
    ,.outport_awaddr_o  (outport_awaddr_o)
    ,.outport_awlen_o   (outport_awlen_o)
    ,.outport_awsize_o  (outport_awsize_o)
    ,.outport_awburst_o (outport_awburst_o)
    ,.outport_awlock_o  (outport_awlock_o)
    ,.outport_awcache_o (outport_awcache_o)
    ,.outport_awprot_o  (outport_awprot_o)
    ,.outport_awqos_o   (outport_awqos_o)
    ,.outport_wvalid_o  (outport_wvalid_o)
    ,.outport_wready_i  (outport_wready_i)
    ,.outport_wdata_o   (outport_wdata_o)
    ,.outport_wstrb_o   (outport_wstrb_o)
    ,.outport_wlast_o   (outport_wlast_o)
    ,.outport_bvalid_i  (outport_bvalid_i)
    ,.outport_bready_o  (outport_bready_o)
    ,.outport_bid_i     (outport_bid_i)
    ,.outport_bresp_i   (outport_bresp_i)
    ,.outport_arvalid_o (outport_arvalid_o)
    ,.outport_arready_i (outport_arready_i)
    ,.outport_arid_o    (outport_arid_o)
    ,.outport_araddr_o  (outport_araddr_o)
    ,.outport_arlen_o   (outport_arlen_o)
    ,.outport_arsize_o  (outport_arsize_o)
    ,.outport_arburst_o (outport_arburst_o)
    ,.outport_arlock_o  (outport_arlock_o)
    ,.outport_arcache_o (outport_arcache_o)
    ,.outport_arprot_o  (outport_arprot_o)
    ,.outport_arqos_o   (outport_arqos_o)
    ,.outport_rvalid_i  (outport_rvalid_i)
    ,.outport_rready_o  (outport_rready_o)
    ,.outport_rid_i     (outport_rid_i)
    ,.outport_rdata_i   (outport_rdata_i)
    ,.outport_rresp_i   (outport_rresp_i)
    ,.outport_rlast_i   (outport_rlast_i)
);

//-----------------------------------------------------------------
// Assertions
//-----------------------------------------------------------------
`ifdef VERILATOR
assert property (@ (posedge clk_i) disable iff (rst_i)
    dma_cvalid_w |-> !dma_cmd_w.write)
    else $error("HDMI DMA must only read");

// Response errors are not handled by the DMA
assert property (@ (posedge clk_i) disable iff (rst_i)
    outport_rvalid_i && outport_rready_o |-> outport_rresp_i == 2'b00)
    else $error("AXI read error");
`endif

endmodule
