// Raster for the mode in hdmi_pkg
module video_gen
    import hdmi_pkg::*;
(
     input  logic        clk_i
    ,input  logic        rst_i
    ,output logic        blank_o
    ,output logic        hsync_o
    ,output logic        vsync_o
    ,output logic [10:0] x_o
    ,output logic [9:0]  y_o
);
logic [10:0] x_q;
logic [9:0]  y_q;
wire         line_end_w = (x_q == 11'(H_TOTAL - 1));

always_ff @ (posedge clk_i)
if (rst_i)
begin
    x_q <= '0;
    y_q <= '0;
end
else
begin
    x_q <= line_end_w ? 11'd0 : x_q + 11'd1;

    if (line_end_w)
        y_q <= (y_q == 10'(V_TOTAL - 1)) ? 10'd0 : y_q + 10'd1;
end

assign x_o     = x_q;
assign y_o     = y_q;
assign blank_o = (x_q >= 11'(H_ACTIVE)) || (y_q >= 10'(V_ACTIVE));

// Vertical sync changes together with the start of horizontal sync
assign hsync_o = (x_q >= 11'(H_SYNC_START)) && (x_q < 11'(H_SYNC_END));
assign vsync_o = (y_q == 10'(V_SYNC_START)) ? (x_q >= 11'(H_SYNC_START)) :
                 (y_q == 10'(V_SYNC_END))   ? (x_q <  11'(H_SYNC_START)) :
                 (y_q > 10'(V_SYNC_START)) && (y_q < 10'(V_SYNC_END));

endmodule
