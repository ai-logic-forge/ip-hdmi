module hdmi_fb_top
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
    ,output logic       fifo_overflow_o
    ,output logic       fifo_underflow_o
    ,output logic       deadline_error_o
    ,input  logic [31:0] fb_base_i
    ,input  logic        video_enable_i
    ,output logic        video_idle_o
    ,input  logic        audio_byte_swap_i
    ,input  logic        audio_channel_swap_i
    ,input  logic [3:0]  audio_volume_i
    ,output logic [4:0]  error_events_o
    ,input  logic [31:4] audio_ring_base_i
    ,input  logic [8:0]  audio_ring_size_i
    ,input  logic [8:0]  audio_wr_count_i
    ,output logic [8:0]  audio_rd_count_o
    ,input  logic        audio_enable_i
    ,input  logic        audio_ring_reset_i
    ,output logic        audio_idle_o
    ,output logic        audio_underrun_o
    ,output logic        underflow_o
    ,output logic        frame_done_o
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
import hdmi_pkg::*;
logic [7:0] red_w;
logic [7:0] green_w;
logic [7:0] blue_w;
logic blank_w;
logic hsync_w;
logic vsync_w;
logic [10:0] x_w;
logic [9:0] y_w;
logic frame_w;
logic source_valid_w;
logic signed [15:0] source_left_w;
logic signed [15:0] source_right_w;
logic fifo_valid_w;
logic signed [15:0] fifo_left_w;
logic signed [15:0] fifo_right_w;
logic pop_w;
logic [4:0] fifo_level_w;
logic video_event_w;
logic audio_event_w;
logic deadline_event_w;
logic [15:0] left_bytes_w;
logic [15:0] right_bytes_w;
logic signed [15:0] left_pcm_w;
logic signed [15:0] right_pcm_w;
logic signed [15:0] left_scaled_w;
logic signed [15:0] right_scaled_w;
logic [3:0] shift_w;

assign left_bytes_w  = audio_byte_swap_i ? {source_left_w[7:0], source_left_w[15:8]} : source_left_w;
assign right_bytes_w = audio_byte_swap_i ? {source_right_w[7:0], source_right_w[15:8]} : source_right_w;
assign left_pcm_w    = audio_channel_swap_i ? right_bytes_w : left_bytes_w;
assign right_pcm_w   = audio_channel_swap_i ? left_bytes_w : right_bytes_w;
assign shift_w       = 4'd15 - audio_volume_i;
assign left_scaled_w  = audio_volume_i == 0 ? 16'sd0 : (left_pcm_w >>> shift_w);
assign right_scaled_w = audio_volume_i == 0 ? 16'sd0 : (right_pcm_w >>> shift_w);

assign error_events_o = {deadline_event_w, pop_w && !fifo_valid_w,
                         source_valid_w && fifo_level_w == 5'd16 && !(pop_w && fifo_valid_w),
                         audio_event_w, video_event_w};
logic packet_valid_w;
logic packet_ready_w;
packet_t audio_packet_w;
packet_t selected_packet_w;
protected_packet_t protected_packet_w;
period_t period_w;
logic [4:0] packet_index_w;
logic slot_request_w;
logic [3:0] nibble0_w;
logic [3:0] nibble1_w;
logic [3:0] nibble2_w;
logic [9:0] lane0_w;
logic [9:0] lane1_w;
logic [9:0] lane2_w;

logic video_cvalid_w;
logic video_cready_w;
logic [31:0] video_caddr_w;
logic [7:0] video_clen_w;
logic video_rvalid_w;
logic video_rready_w;
logic audio_cvalid_w;
logic audio_cready_w;
logic [31:0] audio_caddr_w;
logic audio_rvalid_w;
logic audio_rready_w;
logic stalled_q;
logic stalled_audio_q;
logic select_audio_w;

assign select_audio_w  = stalled_q ? stalled_audio_q : audio_cvalid_w;
assign outport_cvalid_o = select_audio_w ? audio_cvalid_w : video_cvalid_w;
assign outport_caddr_o  = select_audio_w ? audio_caddr_w : video_caddr_w;
assign outport_cid_o    = select_audio_w ? AUDIO_ID : VIDEO_ID;
assign outport_cwrite_o = 1'b0;
assign outport_ctype_o  = 3'b001;
assign outport_clen_o   = select_audio_w ? 8'd1 : video_clen_w;
assign outport_csize_o  = 3'd3;
assign outport_cfirst_o = 1'b1;
assign outport_clast_o  = 1'b1;
assign outport_cdata_o  = '0;
assign outport_cstrb_o  = '0;

assign audio_cready_w = outport_cready_i && select_audio_w;
assign video_cready_w = outport_cready_i && !select_audio_w;
assign audio_rvalid_w = outport_rvalid_i && outport_rid_i == AUDIO_ID;
assign video_rvalid_w = outport_rvalid_i && outport_rid_i == VIDEO_ID;
assign outport_rready_o = (outport_rid_i == AUDIO_ID && audio_rready_w) ||
                          (outport_rid_i == VIDEO_ID && video_rready_w);

always_ff @ (posedge clk_i)
if (rst_i)
begin
    stalled_q       <= 1'b0;
    stalled_audio_q <= 1'b0;
end
else
begin
    stalled_q       <= outport_cvalid_o && !outport_cready_i;
    stalled_audio_q <= select_audio_w;
end

initial
    assert (AUDIO_ID != VIDEO_ID)
        else $fatal(1, "Audio and video require distinct SBM IDs");

assert property (@ (posedge clk_i) disable iff (rst_i)
    outport_cvalid_o && !outport_cready_i |=>
    outport_cvalid_o && $stable({outport_cid_o, outport_caddr_o}));

//-----------------------------------------------------------------
// Shared SBM command arbitration and response routing
//-----------------------------------------------------------------
/* verilator lint_off PINCONNECTEMPTY */
hdmi_video_dma #(.BUS_ID(VIDEO_ID)) u_video
(
     .clk_i(clk_i), .rst_i(rst_i), .vga_red_o(red_w), .vga_green_o(green_w), .vga_blue_o(blue_w)
    ,.vga_blank_o(blank_w), .vga_hsync_o(hsync_w), .vga_vsync_o(vsync_w)
    ,.x_o(x_w), .y_o(y_w), .line_start_o(), .frame_start_o(frame_w)
    ,.fb_base_i(fb_base_i), .enable_i(video_enable_i), .idle_o(video_idle_o)
    ,.underflow_event_o(video_event_w)
    ,.underflow_o(underflow_o)
    ,.frame_done_o(frame_done_o)
    ,.outport_cvalid_o(video_cvalid_w)
    ,.outport_cready_i(video_cready_w)
    ,.outport_cwrite_o()
    ,.outport_caddr_o(video_caddr_w)
    ,.outport_ctype_o()
    ,.outport_cid_o()
    ,.outport_clen_o(video_clen_w)
    ,.outport_csize_o()
    ,.outport_cfirst_o()
    ,.outport_clast_o()
    ,.outport_cdata_o()
    ,.outport_cstrb_o()
    ,.outport_rvalid_i(video_rvalid_w)
    ,.outport_rdata_i(outport_rdata_i)
    ,.outport_rready_o(video_rready_w)
);
hdmi_audio_dma u_audio_dma
(
     .clk_i(clk_i), .rst_i(rst_i)
    ,.ring_base_i(audio_ring_base_i), .ring_size_i(audio_ring_size_i)
    ,.wr_count_i(audio_wr_count_i), .rd_count_o(audio_rd_count_o)
    ,.enable_i(audio_enable_i), .ring_reset_i(audio_ring_reset_i), .idle_o(audio_idle_o)
    ,.cmd_valid_o(audio_cvalid_w), .cmd_ready_i(audio_cready_w), .cmd_addr_o(audio_caddr_w)
    ,.resp_valid_i(audio_rvalid_w), .resp_data_i(outport_rdata_i), .resp_ready_o(audio_rready_w)
    ,.sample_valid_o(source_valid_w), .left_o(source_left_w), .right_o(source_right_w)
    ,.underrun_o(audio_underrun_o), .underrun_event_o(audio_event_w)
);
hdmi_audio_fifo u_fifo
(
     .clk_i(clk_i), .rst_i(rst_i), .push_i(source_valid_w)
    ,.left_i(left_scaled_w), .right_i(right_scaled_w), .pop_i(pop_w)
    ,.valid_o(fifo_valid_w), .left_o(fifo_left_w), .right_o(fifo_right_w), .level_o(fifo_level_w)
    ,.overflow_o(fifo_overflow_o), .underflow_o(fifo_underflow_o)
);
hdmi_audio_packet u_audio
(
     .clk_i(clk_i), .rst_i(rst_i), .sample_valid_i(fifo_valid_w)
    ,.left_i(fifo_left_w), .right_i(fifo_right_w), .packet_ready_i(packet_ready_w)
    ,.sample_pop_o(pop_w), .packet_valid_o(packet_valid_w), .packet_o(audio_packet_w)
);

//-----------------------------------------------------------------
// Fixed calendar and packet snapshot; snapshot settles during preamble
//-----------------------------------------------------------------
hdmi_period u_period
(
     .rst_i(rst_i), .x_i(x_w), .y_i(y_w)
    ,.blank_i(blank_w), .hsync_i(hsync_w), .vsync_i(vsync_w)
    ,.period_o(period_w), .packet_index_o(packet_index_w), .slot_request_o(slot_request_w)
    ,.hsync_o(), .vsync_o()
);
hdmi_packet_scheduler u_scheduler
(
     .clk_i(clk_i), .rst_i(rst_i), .frame_start_i(frame_w), .slot_request_i(slot_request_w)
    ,.packet_valid_i(packet_valid_w), .packet_i(audio_packet_w), .packet_ready_o(packet_ready_w)
    ,.selected_packet_o(selected_packet_w), .selected_valid_o(), .deadline_error_o(deadline_error_o), .deadline_event_o(deadline_event_w)
);
/* verilator lint_on PINCONNECTEMPTY */
hdmi_packet_ecc u_ecc
(
     .clk_i(clk_i), .rst_i(rst_i), .start_i(slot_request_w)
    ,.packet_i(selected_packet_w), .protected_packet_o(protected_packet_w)
);
hdmi_island_mapper u_mapper
(
     .packet_i(protected_packet_w), .packet_index_i(packet_index_w), .hsync_i(hsync_w), .vsync_i(vsync_w)
    ,.lane0_o(nibble0_w), .lane1_o(nibble1_w), .lane2_o(nibble2_w)
);

//-----------------------------------------------------------------
// Common symbol pipeline followed by related-clock serialization
//-----------------------------------------------------------------
hdmi_symbols u_symbols
(
     .clk_i(clk_i), .rst_i(rst_i), .red_i(red_w), .green_i(green_w), .blue_i(blue_w)
    ,.period_i(period_w), .hsync_i(hsync_w), .vsync_i(vsync_w)
    ,.island0_i(nibble0_w), .island1_i(nibble1_w), .island2_i(nibble2_w)
    ,.lane0_o(lane0_w), .lane1_o(lane1_w), .lane2_o(lane2_w)
);
hdmi_serializer u_serializer
(
     .clk_i(clk_i), .rst_i(rst_i), .clk_x5_i(clk_x5_i), .clk_x2p5_i(clk_x2p5_i), .rst_x2p5_i(rst_x2p5_i)
    ,.lane0_i(lane0_w), .lane1_i(lane1_w), .lane2_i(lane2_w)
    ,.tmds_data_o(tmds_data_o), .tmds_clock_o(tmds_clock_o)
);

endmodule
