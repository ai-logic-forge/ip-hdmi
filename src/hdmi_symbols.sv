// Common two-register pipeline: inputs sampled at edge N appear after edge N+1.
module hdmi_symbols
(
     input  logic              clk_i
    // Legacy TMDS encoders assert reset asynchronously; this wrapper samples
    // the same reset synchronously. Release must be synchronized to clk_i.
    /* verilator lint_off SYNCASYNCNET */
    ,input  logic              rst_i
    /* verilator lint_on SYNCASYNCNET */
    ,input  logic [7:0]        red_i
    ,input  logic [7:0]        green_i
    ,input  logic [7:0]        blue_i
    ,input  hdmi_pkg::period_t period_i
    ,input  logic              hsync_i
    ,input  logic              vsync_i
    ,input  logic [3:0]        island0_i
    ,input  logic [3:0]        island1_i
    ,input  logic [3:0]        island2_i
    ,output logic [9:0]        lane0_o
    ,output logic [9:0]        lane1_o
    ,output logic [9:0]        lane2_o
);
import hdmi_pkg::*;
logic video_w;
logic [9:0] video0_w;
logic [9:0] video1_w;
logic [9:0] video2_w;
logic [3:0] nibble0_w;
logic [9:0] terc0_w;
logic [9:0] terc1_w;
logic [9:0] terc2_w;
logic [9:0] other0_w;
logic [9:0] other1_w;
logic [9:0] other2_w;
logic [9:0] other0_q;
logic [9:0] other1_q;
logic [9:0] other2_q;
logic video_q;
logic [9:0] lane0_q;
logic [9:0] lane1_q;
logic [9:0] lane2_q;

function automatic logic [9:0] control_symbol(input logic [1:0] control);
    case (control)
    2'b00: return 10'b1101010100;
    2'b01: return 10'b0010101011;
    2'b10: return 10'b0101010100;
    default: return 10'b1010101011;
    endcase
endfunction

assign video_w   = period_i == PERIOD_VIDEO;
assign nibble0_w = period_i == PERIOD_ISLAND_GUARD ? {2'b11, vsync_i, hsync_i} : island0_i;

dvi_tmds_encoder u_video0
(
     .clk_i(clk_i), .rst_i(rst_i), .data_i(blue_i)
    ,.control_i(2'b00), .blank_i(!video_w), .encoded_o(video0_w)
);
dvi_tmds_encoder u_video1
(
     .clk_i(clk_i), .rst_i(rst_i), .data_i(green_i)
    ,.control_i(2'b00), .blank_i(!video_w), .encoded_o(video1_w)
);
dvi_tmds_encoder u_video2
(
     .clk_i(clk_i), .rst_i(rst_i), .data_i(red_i)
    ,.control_i(2'b00), .blank_i(!video_w), .encoded_o(video2_w)
);
hdmi_terc4 u_terc0 (.data_i(nibble0_w), .symbol_o(terc0_w));
hdmi_terc4 u_terc1 (.data_i(island1_i), .symbol_o(terc1_w));
hdmi_terc4 u_terc2 (.data_i(island2_i), .symbol_o(terc2_w));

//-----------------------------------------------------------------
// Non-video candidates; sync stays live in control and island bands
//-----------------------------------------------------------------
always_comb
begin
    other0_w = control_symbol({vsync_i, hsync_i});
    other1_w = control_symbol(2'b00);
    other2_w = control_symbol(2'b00);

    case (period_i)
    PERIOD_VIDEO_PREAMBLE:
        other1_w = control_symbol(2'b01);
    PERIOD_ISLAND_PREAMBLE:
    begin
        other1_w = control_symbol(2'b01);
        other2_w = control_symbol(2'b01);
    end
    PERIOD_VIDEO_GUARD:
    begin
        other0_w = 10'b1011001100;
        other1_w = 10'b0100110011;
        other2_w = 10'b1011001100;
    end
    PERIOD_ISLAND_GUARD:
    begin
        other0_w = terc0_w;
        other1_w = 10'b0100110011;
        other2_w = 10'b0100110011;
    end
    PERIOD_ISLAND_DATA:
    begin
        other0_w = terc0_w;
        other1_w = terc1_w;
        other2_w = terc2_w;
    end
    default: ;
    endcase
end

//-----------------------------------------------------------------
// Match the existing TMDS encoder register, then register all lanes
//-----------------------------------------------------------------
always_ff @ (posedge clk_i)
if (rst_i)
begin
    video_q  <= 1'b0;
    other0_q <= 10'b1101010100;
    other1_q <= 10'b1101010100;
    other2_q <= 10'b1101010100;
    lane0_q  <= 10'b1101010100;
    lane1_q  <= 10'b1101010100;
    lane2_q  <= 10'b1101010100;
end
else
begin
    video_q  <= video_w;
    other0_q <= other0_w;
    other1_q <= other1_w;
    other2_q <= other2_w;
    lane0_q  <= video_q ? video0_w : other0_q;
    lane1_q  <= video_q ? video1_w : other1_q;
    lane2_q  <= video_q ? video2_w : other2_q;
end

assign lane0_o = lane0_q;
assign lane1_o = lane1_q;
assign lane2_o = lane2_q;

assert property (@ (posedge clk_i) disable iff (rst_i)
    period_i <= PERIOD_ISLAND_DATA)
    else $error("Unsupported HDMI symbol mode");

endmodule
