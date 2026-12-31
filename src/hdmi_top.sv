module hdmi_top
#(
     parameter logic [15:0] VIDEO_ID = 16'd0
    ,parameter logic [15:0] AUDIO_ID = 16'd1
)
(
     input  logic       clk_i
    ,input  logic       clk_x5_i
    ,input  logic       clk_x2p5_i
    ,input  logic       rst_i
    ,input  logic       rst_x2p5_i
    ,output logic [2:0] tmds_data_o
    ,output logic       tmds_clock_o
    ,input  logic        psel_i
    ,input  logic        penable_i
    ,input  logic        pwrite_i
    ,input  logic [7:0]  paddr_i
    ,input  logic [31:0] pwdata_i
    ,output logic [31:0] prdata_o
    ,output logic        pready_o
    ,output logic        pslverr_o
    ,output logic        irq_o
    ,output logic        outport_cvalid_o
    ,input  logic        outport_cready_i
    ,output logic        outport_cwrite_o
    ,output logic [31:0] outport_caddr_o
    ,output logic [2:0]  outport_ctype_o
    ,output logic [15:0] outport_cid_o
    ,output logic [7:0]  outport_clen_o
    ,output logic [2:0]  outport_csize_o
    ,output logic        outport_cfirst_o
    ,output logic        outport_clast_o
    ,output logic [63:0] outport_cdata_o
    ,output logic [7:0]  outport_cstrb_o
    ,input  logic        outport_rvalid_i
    ,input  logic [15:0] outport_rid_i
    ,input  logic [63:0] outport_rdata_i
    ,output logic        outport_rready_o
);
localparam logic [7:0] CONTROL         = 8'h00;
localparam logic [7:0] STATUS          = 8'h04;
localparam logic [7:0] IRQ_STATUS      = 8'h08;
localparam logic [7:0] IRQ_ENABLE      = 8'h0c;
localparam logic [7:0] FB_BASE         = 8'h10;
localparam logic [7:0] AUDIO_RING_BASE = 8'h14;
localparam logic [7:0] AUDIO_RING_SIZE = 8'h18;
localparam logic [7:0] AUDIO_WR_COUNT  = 8'h1c;
localparam logic [7:0] AUDIO_RD_COUNT  = 8'h20;
localparam logic [7:0] COMMAND         = 8'h24;
localparam logic [7:0] AUDIO_CONFIG    = 8'h28;
localparam logic [7:0] AUDIO_VOLUME    = 8'h2c;

logic [1:0] control_q;
logic [6:0] irq_status_q;
logic [6:0] irq_enable_q;
logic [31:7] fb_base_q;
logic [31:4] audio_base_q;
logic [8:0] audio_size_q;
logic [8:0] audio_wr_q;
logic [8:0] audio_rd_w;
logic [1:0] audio_config_q;
logic [3:0] audio_volume_q;
logic ring_locked_q;
logic video_idle_w;
logic audio_idle_w;
logic frame_done_w;
logic [4:0] error_events_w;
logic write_w;
logic control_write_w;
logic ring_write_w;
logic ring_reset_w;
logic ring_writable_w;
logic size_valid_w;
logic config_error_w;
logic [6:0] irq_clear_w;

assign pready_o        = 1'b1;
assign pslverr_o       = 1'b0;
assign write_w         = !rst_i && psel_i && penable_i && pwrite_i;
assign control_write_w = write_w && paddr_i == CONTROL;
assign ring_write_w    = write_w && (paddr_i == AUDIO_RING_BASE || paddr_i == AUDIO_RING_SIZE);
assign ring_reset_w    = write_w && paddr_i == COMMAND && pwdata_i[0] && audio_idle_w;
assign ring_writable_w = audio_idle_w && !ring_locked_q;
assign size_valid_w    = audio_size_q != 0 && audio_size_q <= 9'd256 &&
                         (audio_size_q & (audio_size_q - 9'd1)) == 0;
assign config_error_w  = (ring_write_w && !ring_writable_w) ||
                         (control_write_w && pwdata_i[1] && !size_valid_w);
assign irq_clear_w     = write_w && paddr_i == IRQ_STATUS ? pwdata_i[6:0] : '0;
assign irq_o           = |(irq_status_q & irq_enable_q);

always_comb
begin
    prdata_o = '0;
    case (paddr_i)
    CONTROL:         prdata_o[1:0]  = control_q;
    STATUS:          prdata_o[1:0]  = {audio_idle_w, video_idle_w};
    IRQ_STATUS:      prdata_o[6:0]  = irq_status_q;
    IRQ_ENABLE:      prdata_o[6:0]  = irq_enable_q;
    FB_BASE:         prdata_o[31:7] = fb_base_q;
    AUDIO_RING_BASE: prdata_o[31:4] = audio_base_q;
    AUDIO_RING_SIZE: prdata_o[8:0]  = audio_size_q;
    AUDIO_WR_COUNT:  prdata_o[8:0]  = audio_wr_q;
    AUDIO_RD_COUNT:  prdata_o[8:0]  = audio_rd_w;
    AUDIO_CONFIG:    prdata_o[1:0]  = audio_config_q;
    AUDIO_VOLUME:    prdata_o[3:0]  = audio_volume_q;
    default:         prdata_o       = '0;
    endcase
end

always_ff @ (posedge clk_i)
if (rst_i)
begin
    control_q      <= '0;
    irq_status_q   <= '0;
    irq_enable_q   <= '0;
    fb_base_q      <= '0;
    audio_base_q   <= '0;
    audio_size_q   <= '0;
    audio_wr_q     <= '0;
    audio_config_q <= '0;
    audio_volume_q <= '0;
    ring_locked_q  <= 1'b0;
end
else
begin
    irq_status_q <= (irq_status_q & ~irq_clear_w) |
                    {config_error_w, error_events_w, frame_done_w};

    if (control_write_w)
        control_q <= {pwdata_i[1] && size_valid_w, pwdata_i[0]};

    if (ring_reset_w)
    begin
        audio_wr_q    <= '0;
        ring_locked_q <= 1'b0;
    end
    else if (control_write_w && pwdata_i[1] && size_valid_w)
        ring_locked_q <= 1'b1;

    if (write_w)
    begin
        case (paddr_i)
        IRQ_ENABLE:      irq_enable_q   <= pwdata_i[6:0];
        FB_BASE:         fb_base_q      <= pwdata_i[31:7];
        AUDIO_RING_BASE:
            if (ring_writable_w)
                audio_base_q <= pwdata_i[31:4];
        AUDIO_RING_SIZE:
            if (ring_writable_w)
                audio_size_q <= pwdata_i[8:0];
        AUDIO_WR_COUNT:  audio_wr_q     <= pwdata_i[8:0];
        AUDIO_CONFIG:    audio_config_q <= pwdata_i[1:0];
        AUDIO_VOLUME:    audio_volume_q <= pwdata_i[3:0];
        default: ;
        endcase
    end
end

/* verilator lint_off PINCONNECTEMPTY */
hdmi_fb_top #(.VIDEO_ID(VIDEO_ID), .AUDIO_ID(AUDIO_ID)) u_fb
(
     .clk_i(clk_i), .clk_x5_i(clk_x5_i), .clk_x2p5_i(clk_x2p5_i), .rst_i(rst_i), .rst_x2p5_i(rst_x2p5_i)
    ,.tmds_data_o(tmds_data_o), .tmds_clock_o(tmds_clock_o)
    ,.fb_base_i({fb_base_q, 7'b0}), .video_enable_i(control_q[0]), .video_idle_o(video_idle_w)
    ,.audio_ring_base_i(audio_base_q), .audio_ring_size_i(audio_size_q)
    ,.audio_wr_count_i(audio_wr_q), .audio_rd_count_o(audio_rd_w)
    ,.audio_enable_i(control_q[1]), .audio_ring_reset_i(ring_reset_w), .audio_idle_o(audio_idle_w)
    ,.audio_byte_swap_i(audio_config_q[0]), .audio_channel_swap_i(audio_config_q[1])
    ,.audio_volume_i(audio_volume_q), .error_events_o(error_events_w), .frame_done_o(frame_done_w)
    ,.fifo_overflow_o(), .fifo_underflow_o(), .deadline_error_o(), .underflow_o(), .audio_underrun_o()
    ,.outport_cvalid_o(outport_cvalid_o)
    ,.outport_cready_i(outport_cready_i)
    ,.outport_cwrite_o(outport_cwrite_o)
    ,.outport_caddr_o(outport_caddr_o)
    ,.outport_ctype_o(outport_ctype_o)
    ,.outport_cid_o(outport_cid_o)
    ,.outport_clen_o(outport_clen_o)
    ,.outport_csize_o(outport_csize_o)
    ,.outport_cfirst_o(outport_cfirst_o)
    ,.outport_clast_o(outport_clast_o)
    ,.outport_cdata_o(outport_cdata_o)
    ,.outport_cstrb_o(outport_cstrb_o)
    ,.outport_rvalid_i(outport_rvalid_i)
    ,.outport_rid_i(outport_rid_i)
    ,.outport_rdata_i(outport_rdata_i)
    ,.outport_rready_o(outport_rready_o)
);
/* verilator lint_on PINCONNECTEMPTY */
endmodule
